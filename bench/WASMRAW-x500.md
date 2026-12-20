# WebAssembly and native benchmark — raw measurements

Generated `2026-12-20T01:34:19Z` by `bench/wasmraw.py report`. Generated file; the next run
overwrites it. Every number below is in [`results/wasmraw-x500.json`](results/wasmraw-x500.json), with every individual
sample.

| Item | Value |
|---|---|
| Commit | `3b98fa67542d56251a75ce63d90c4b22e811db15` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/50549020055 |
| Workload scale | ×500 (`BENCH_SCALE` in every source) |
| Timed runs per cell | 10 |
| Timed compiles per artefact | 3 |
| Per-run timeout | 1800 s |
| Run-order seed | 1156896151 |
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
| 1 | `blake2b` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 2 | `bloom_filter` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 3 | `captured_closure_queue` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 4 | `chacha20` | Intel(R) Xeon(R) 6973P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365584 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 5 | `collatz` | INTEL(R) XEON(R) PLATINUM 8573C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365588 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 6 | `csv_table_pipeline` | INTEL(R) XEON(R) PLATINUM 8573C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365588 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 7 | `dynamic_method_mix` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16370880 | `Linux 7.0.0-1024-azure x86_64` | — |
| 8 | `fib` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 9 | `hash_join` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 10 | `histogram_bins` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 11 | `json_parse` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 12 | `lcg` | INTEL(R) XEON(R) PLATINUM 8573C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365588 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 13 | `matmul` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 14 | `nbody` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077508 | `Linux 7.0.0-1021-aws x86_64` | — |
| 15 | `packet_classifier` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077508 | `Linux 7.0.0-1021-aws x86_64` | — |
| 16 | `payload_state_machine` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 17 | `poly1305` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077504 | `Linux 7.0.0-1021-aws x86_64` | — |
| 18 | `prefix_scan` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 19 | `ring_write` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077508 | `Linux 7.0.0-1021-aws x86_64` | — |
| 20 | `safe_record_array` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |
| 21 | `sha512` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 22 | `sieve` | INTEL(R) XEON(R) PLATINUM 8573C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365584 | `Linux 7.0.0-1024-azure x86_64` | schedutil |
| 23 | `sort_window` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366600 | `Linux 7.0.0-1024-azure x86_64` | — |
| 24 | `x25519` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366604 | `Linux 7.0.0-1024-azure x86_64` | — |

CPU flags per part (the dispatch-relevant set `bench/cpu_env.py` reads):

* part 0: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 1: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 2: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 3: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 4: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 5: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 6: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 7: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 8: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 9: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 10: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 11: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 12: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 13: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 14: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 15: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 16: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 17: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 18: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 19: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 20: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 21: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 22: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 23: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 24: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`

## Toolchains

| Tool | Version |
|---|---|
| nurl | `v0.104.0-25-g3b98fa675` |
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
| 1 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 2 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 3 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 4 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 5 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 6 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 7 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 8 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 9 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 10 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 11 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 12 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 13 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 14 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 15 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 16 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 17 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 18 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 19 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 20 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 21 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 22 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 23 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 24 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |

The two words are `chacha20poly1305_cpu_tier` and `x25519_cpu_tier`
(`stdlib/std/chacha20poly1305.nu`, `stdlib/std/x25519.nu`).

## Native cells

Median wall-clock ms. Bold: lowest in the table's row.

| Benchmark | NURL | NURL dispatch-off | NURL -march | C | C -march | Rust | Rust -march |
|---|---:|---:|---:|---:|---:|---:|---:|
| _(floor, measured in the `lcg` job)_ | _0.685_ | _0.664_ | _0.687_ | _0.705_ | _0.719_ | _0.875_ | _0.894_ |
| `lcg` | 20036.378 | 20051.199 | 20039.642 | 20037.966 | 20043.597 | 20047.368 | **20033.672** |
| `packet_classifier` | **25566.318** | 25571.421 | 28538.710 | 27394.071 | 27772.767 | 27402.071 | 27773.882 |
| `ring_write` | 16960.306 | 16970.212 | **15796.407** | 17219.239 | 16667.527 | 16923.909 | 16583.500 |
| `histogram_bins` | 16555.322 | 16555.357 | **16360.056** | 16554.013 | 16360.526 | 16553.983 | 16361.776 |
| `prefix_scan` | **7445.278** | 7491.706 | 7525.256 | 7469.917 | 7459.114 | 7475.454 | 7464.662 |
| `binary_search` | 17849.373 | 17827.958 | **14995.311** | 17835.203 | 17847.483 | 18249.369 | 17854.976 |
| `sort_window` | 12768.268 | 12759.887 | 12449.897 | 33536.492 | 34171.412 | 12449.898 | **12449.055** |
| `bloom_filter` | 6027.821 | 6026.478 | 6020.786 | 7240.579 | 5939.432 | 7239.584 | **5744.972** |
| `hash_join` | **12511.880** | 12512.416 | 14171.816 | 13928.322 | 13511.355 | 14008.164 | 13537.406 |
| `sieve` | 16180.142 | 16447.252 | **15012.997** | 16554.561 | 15071.547 | 16122.437 | 15051.997 |
| `fib` | 10111.351 | 10115.106 | **10107.744** | 10596.041 | 10603.116 | 12149.527 | 12146.026 |
| `collatz` | 11726.006 | 11666.435 | 11282.938 | 11738.577 | **11241.154** | 11680.484 | 11293.521 |
| `matmul` | 15474.845 | 15458.390 | 17835.577 | 15508.687 | 17905.527 | **15435.204** | 17931.313 |
| `json_parse` | 2105.783 | 2102.140 | **2098.323** | 4766.416 | 4779.559 | 7077.278 | 7026.174 |
| `nbody` | 12071.780 | 12067.825 | 14053.326 | 12600.878 | 14083.689 | **11099.835** | 11901.378 |
| `safe_record_array` | 23729.513 | 23724.429 | **21939.044** | 22717.912 | 22479.860 | 27369.352 | 28252.238 |
| `payload_state_machine` | 31510.499 | 31523.430 | 31006.980 | 30547.561 | **30313.241** | 30664.119 | 30665.179 |
| `captured_closure_queue` | 36712.702 | 36845.912 | **36414.479** | 37222.914 | 37234.492 | 40255.003 | 39416.861 |
| `dynamic_method_mix` | 49632.293 | 49439.207 | 61865.287 | 53562.040 | **48190.183** | 60385.457 | 60599.478 |
| `csv_table_pipeline` | **32686.223** | 32717.761 | 32937.932 | 47766.998 | 46397.235 | 35241.258 | 35335.029 |
| `chacha20` | **1204.049** | 5644.056 | 1367.473 | 12196.243 | 11469.761 | 12360.386 | 13316.511 |
| `poly1305` | 3415.533 | 9008.726 | **3395.680** | 9383.867 | 8650.165 | 9376.393 | 8668.501 |
| `blake2b` | 11994.251 | 11992.283 | **11745.586** | 21427.428 | 20417.639 | 23841.647 | 22263.658 |
| `sha512` | 14139.182 | 14159.983 | 13354.668 | 16549.256 | 13664.456 | 15839.246 | **12827.267** |
| `x25519` | **13833.021** | 17274.194 | 14134.692 | 24151.462 | 22482.867 | 22860.453 | 23525.649 |

## wasm cells

Median wall-clock ms. Bold: lowest in the table's row.

| Benchmark | NURL wasmtime | NURL nwasm | C wasmtime | C nwasm | Rust wasmtime | Rust nwasm |
|---|---:|---:|---:|---:|---:|---:|
| _(floor, measured in the `lcg` job)_ | _9.116_ | _2.450_ | _5.989_ | _1.699_ | _32.479_ | _3.254_ |
| `lcg` | 20067.954 | **20025.650** | 20071.320 | 20058.580 | 20076.927 | 20048.971 |
| `packet_classifier` | 19718.605 | **19448.927** | 19740.908 | 19457.688 | 20529.500 | 19474.700 |
| `ring_write` | 20789.514 | 18025.760 | 20780.948 | **17662.641** | 20780.471 | 17682.801 |
| `histogram_bins` | 21648.379 | **17010.532** | 19758.059 | 17405.182 | 20910.071 | 17015.627 |
| `prefix_scan` | 2107.442 | **1952.625** | 2376.430 | 2077.909 | 2117.927 | 1954.660 |
| `binary_search` | 28676.587 | **24045.851** | 30028.531 | 24334.301 | 29597.337 | 25659.360 |
| `sort_window` | 19292.344 | 22160.624 | 14777.836 | 21161.556 | **14361.071** | 20158.578 |
| `bloom_filter` | 6613.596 | **5350.572** | 6858.019 | 5395.841 | 6436.721 | 5420.776 |
| `hash_join` | 20713.060 | **18433.046** | 18595.753 | 19038.823 | 20492.027 | 18815.822 |
| `sieve` | 17780.592 | 18790.503 | 19891.199 | 19079.322 | 18849.460 | **17440.229** |
| `fib` | 16764.612 | 11752.500 | 15941.101 | 11753.816 | 15525.847 | **11408.145** |
| `collatz` | 14652.473 | 13753.574 | 14647.666 | 13288.322 | 14700.819 | **12999.022** |
| `matmul` | 14793.655 | 13032.502 | 13055.700 | **10913.682** | 12151.031 | 11259.062 |
| `json_parse` | 5337.332 | 5812.513 | **2978.331** | 2978.919 | 5378.226 | 6754.543 |
| `nbody` | 12357.692 | 12539.385 | **11838.926** | 11848.013 | 12130.545 | 12561.185 |
| `safe_record_array` | 31210.910 | 31698.127 | 28808.915 | 30265.403 | **28379.374** | 30201.644 |
| `payload_state_machine` | 77944.573 | 76908.828 | 44425.571 | **43598.328** | 44248.067 | 44876.041 |
| `captured_closure_queue` | **53223.046** | 60629.938 | 57054.426 | 57998.162 | 57075.185 | 62014.071 |
| `dynamic_method_mix` | 86386.619 | 95563.688 | **79448.908** | 97187.495 | 81786.377 | 103189.067 |
| `csv_table_pipeline` | 72832.073 | 68407.405 | 58308.820 | 54815.582 | 55400.133 | **53876.397** |
| `chacha20` | 11473.078 | **11026.469** | 14728.024 | 15465.527 | 14565.462 | 14696.610 |
| `poly1305` | 33175.146 | 26859.941 | 31697.243 | **22313.191** | 37541.832 | 22984.541 |
| `blake2b` | **13991.408** | 14896.017 | 23198.702 | 23787.610 | 30094.262 | 27511.566 |
| `sha512` | **17174.653** | 17626.464 | 18438.139 | 20088.023 | 18352.098 | 19877.790 |
| `x25519` | 112646.680 | 62650.273 | 139307.230 | 61517.197 | 180899.774 | **61260.769** |

## Wins

Per comparison: how many rows each cell won (lowest median wall time). A tie counts
for every tied cell. Rows where a cell of the comparison is not ok are counted only
among the cells that are.

**native, default flags: NURL / C / Rust** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native` | 15 |
| `rust.native` | 7 |
| `c.native` | 3 |

**native, -march=native: NURL / C / Rust** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native.march-native` | 14 |
| `c.native.march-native` | 6 |
| `rust.native.march-native` | 5 |

**native, NURL CPU dispatch off vs C / Rust default flags** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native.dispatch-off` | 15 |
| `rust.native` | 6 |
| `c.native` | 4 |

**wasm on wasmtime: NURL / C / Rust module** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.wasmtime` | 10 |
| `rust.wasm.wasmtime` | 8 |
| `c.wasm.wasmtime` | 7 |

**wasm on nwasm: NURL / C / Rust module** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.nwasm` | 11 |
| `c.wasm.nwasm` | 7 |
| `rust.wasm.nwasm` | 7 |

**NURL module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.nwasm` | 16 |
| `nurl.wasm.wasmtime` | 9 |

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
| `nurl.native.march-native` | 10 |
| `nurl.native` | 4 |
| `nurl.wasm.nwasm` | 4 |
| `c.native.march-native` | 3 |
| `rust.native.march-native` | 2 |
| `rust.native` | 1 |
| `c.wasm.nwasm` | 1 |
| `nurl.native.dispatch-off` | 0 |
| `c.native` | 0 |
| `nurl.wasm.wasmtime` | 0 |
| `c.wasm.wasmtime` | 0 |
| `rust.wasm.wasmtime` | 0 |
| `rust.wasm.nwasm` | 0 |

### Winner per row

`next / winner` is the next-lowest median in the comparison divided by the winner's.

| Benchmark | Comparison | Winner | Median ms | next / winner |
|---|---|---|---:|---:|
| `lcg` | native, default flags: NURL / C / Rust | `nurl.native` | 20036.378 | 1.0001 |
| `lcg` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 20033.672 | 1.0003 |
| `lcg` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 20037.966 | 1.0005 |
| `lcg` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 20067.954 | 1.0002 |
| `lcg` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 20025.650 | 1.0012 |
| `lcg` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 20025.650 | 1.0021 |
| `lcg` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 20058.580 | 1.0006 |
| `lcg` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 20048.971 | 1.0014 |
| `lcg` | all thirteen cells | `nurl.wasm.nwasm` | 20025.650 | 1.0004 |
| `packet_classifier` | native, default flags: NURL / C / Rust | `nurl.native` | 25566.318 | 1.0715 |
| `packet_classifier` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 27772.767 | 1.0000 |
| `packet_classifier` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 25571.421 | 1.0713 |
| `packet_classifier` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 19718.605 | 1.0011 |
| `packet_classifier` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 19448.927 | 1.0005 |
| `packet_classifier` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 19448.927 | 1.0139 |
| `packet_classifier` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 19457.688 | 1.0146 |
| `packet_classifier` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 19474.700 | 1.0542 |
| `packet_classifier` | all thirteen cells | `nurl.wasm.nwasm` | 19448.927 | 1.0005 |
| `ring_write` | native, default flags: NURL / C / Rust | `rust.native` | 16923.909 | 1.0022 |
| `ring_write` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 15796.407 | 1.0498 |
| `ring_write` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 16923.909 | 1.0027 |
| `ring_write` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 20780.471 | 1.0000 |
| `ring_write` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 17662.641 | 1.0011 |
| `ring_write` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 18025.760 | 1.1533 |
| `ring_write` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 17662.641 | 1.1765 |
| `ring_write` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 17682.801 | 1.1752 |
| `ring_write` | all thirteen cells | `nurl.native.march-native` | 15796.407 | 1.0498 |
| `histogram_bins` | native, default flags: NURL / C / Rust | `rust.native` | 16553.983 | 1.0000 |
| `histogram_bins` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 16360.056 | 1.0000 |
| `histogram_bins` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 16553.983 | 1.0000 |
| `histogram_bins` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 19758.059 | 1.0583 |
| `histogram_bins` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 17010.532 | 1.0003 |
| `histogram_bins` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 17010.532 | 1.2726 |
| `histogram_bins` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 17405.182 | 1.1352 |
| `histogram_bins` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 17015.627 | 1.2289 |
| `histogram_bins` | all thirteen cells | `nurl.native.march-native` | 16360.056 | 1.0000 |
| `prefix_scan` | native, default flags: NURL / C / Rust | `nurl.native` | 7445.278 | 1.0033 |
| `prefix_scan` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 7459.114 | 1.0007 |
| `prefix_scan` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 7469.917 | 1.0007 |
| `prefix_scan` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 2107.442 | 1.0050 |
| `prefix_scan` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 1952.625 | 1.0010 |
| `prefix_scan` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 1952.625 | 1.0793 |
| `prefix_scan` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 2077.909 | 1.1437 |
| `prefix_scan` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 1954.660 | 1.0835 |
| `prefix_scan` | all thirteen cells | `nurl.wasm.nwasm` | 1952.625 | 1.0010 |
| `binary_search` | native, default flags: NURL / C / Rust | `c.native` | 17835.203 | 1.0008 |
| `binary_search` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 14995.311 | 1.1902 |
| `binary_search` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 17827.958 | 1.0004 |
| `binary_search` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 28676.587 | 1.0321 |
| `binary_search` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 24045.851 | 1.0120 |
| `binary_search` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 24045.851 | 1.1926 |
| `binary_search` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 24334.301 | 1.2340 |
| `binary_search` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 25659.360 | 1.1535 |
| `binary_search` | all thirteen cells | `nurl.native.march-native` | 14995.311 | 1.1889 |
| `sort_window` | native, default flags: NURL / C / Rust | `rust.native` | 12449.898 | 1.0256 |
| `sort_window` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 12449.055 | 1.0001 |
| `sort_window` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 12449.898 | 1.0249 |
| `sort_window` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 14361.071 | 1.0290 |
| `sort_window` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 20158.578 | 1.0498 |
| `sort_window` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 19292.344 | 1.1487 |
| `sort_window` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 14777.836 | 1.4320 |
| `sort_window` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 14361.071 | 1.4037 |
| `sort_window` | all thirteen cells | `rust.native.march-native` | 12449.055 | 1.0001 |
| `bloom_filter` | native, default flags: NURL / C / Rust | `nurl.native` | 6027.821 | 1.2010 |
| `bloom_filter` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 5744.972 | 1.0338 |
| `bloom_filter` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 6026.478 | 1.2013 |
| `bloom_filter` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 6436.721 | 1.0275 |
| `bloom_filter` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 5350.572 | 1.0085 |
| `bloom_filter` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 5350.572 | 1.2361 |
| `bloom_filter` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 5395.841 | 1.2710 |
| `bloom_filter` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 5420.776 | 1.1874 |
| `bloom_filter` | all thirteen cells | `nurl.wasm.nwasm` | 5350.572 | 1.0085 |
| `hash_join` | native, default flags: NURL / C / Rust | `nurl.native` | 12511.880 | 1.1132 |
| `hash_join` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 13511.355 | 1.0019 |
| `hash_join` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 12512.416 | 1.1132 |
| `hash_join` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 18595.753 | 1.1020 |
| `hash_join` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 18433.046 | 1.0208 |
| `hash_join` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 18433.046 | 1.1237 |
| `hash_join` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 18595.753 | 1.0238 |
| `hash_join` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 18815.822 | 1.0891 |
| `hash_join` | all thirteen cells | `nurl.native` | 12511.880 | 1.0000 |
| `sieve` | native, default flags: NURL / C / Rust | `rust.native` | 16122.437 | 1.0036 |
| `sieve` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 15012.997 | 1.0026 |
| `sieve` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 16122.437 | 1.0201 |
| `sieve` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 17780.592 | 1.0601 |
| `sieve` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 17440.229 | 1.0774 |
| `sieve` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 17780.592 | 1.0568 |
| `sieve` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 19079.322 | 1.0426 |
| `sieve` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 17440.229 | 1.0808 |
| `sieve` | all thirteen cells | `nurl.native.march-native` | 15012.997 | 1.0026 |
| `fib` | native, default flags: NURL / C / Rust | `nurl.native` | 10111.351 | 1.0479 |
| `fib` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 10107.744 | 1.0490 |
| `fib` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 10115.106 | 1.0475 |
| `fib` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 15525.847 | 1.0267 |
| `fib` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 11408.145 | 1.0302 |
| `fib` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 11752.500 | 1.4265 |
| `fib` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 11753.816 | 1.3562 |
| `fib` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 11408.145 | 1.3609 |
| `fib` | all thirteen cells | `nurl.native.march-native` | 10107.744 | 1.0004 |
| `collatz` | native, default flags: NURL / C / Rust | `rust.native` | 11680.484 | 1.0039 |
| `collatz` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 11241.154 | 1.0037 |
| `collatz` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 11666.435 | 1.0012 |
| `collatz` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 14647.666 | 1.0003 |
| `collatz` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 12999.022 | 1.0223 |
| `collatz` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 13753.574 | 1.0654 |
| `collatz` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 13288.322 | 1.1023 |
| `collatz` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 12999.022 | 1.1309 |
| `collatz` | all thirteen cells | `c.native.march-native` | 11241.154 | 1.0037 |
| `matmul` | native, default flags: NURL / C / Rust | `rust.native` | 15435.204 | 1.0026 |
| `matmul` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 17835.577 | 1.0039 |
| `matmul` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 15435.204 | 1.0015 |
| `matmul` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 12151.031 | 1.0745 |
| `matmul` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 10913.682 | 1.0316 |
| `matmul` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 13032.502 | 1.1351 |
| `matmul` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 10913.682 | 1.1963 |
| `matmul` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 11259.062 | 1.0792 |
| `matmul` | all thirteen cells | `c.wasm.nwasm` | 10913.682 | 1.0316 |
| `json_parse` | native, default flags: NURL / C / Rust | `nurl.native` | 2105.783 | 2.2635 |
| `json_parse` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 2098.323 | 2.2778 |
| `json_parse` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 2102.140 | 2.2674 |
| `json_parse` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 2978.331 | 1.7921 |
| `json_parse` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 2978.919 | 1.9512 |
| `json_parse` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 5337.332 | 1.0890 |
| `json_parse` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 2978.331 | 1.0002 |
| `json_parse` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 5378.226 | 1.2559 |
| `json_parse` | all thirteen cells | `nurl.native.march-native` | 2098.323 | 1.0018 |
| `nbody` | native, default flags: NURL / C / Rust | `rust.native` | 11099.835 | 1.0876 |
| `nbody` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 11901.378 | 1.1808 |
| `nbody` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 11099.835 | 1.0872 |
| `nbody` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 11838.926 | 1.0246 |
| `nbody` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 11848.013 | 1.0584 |
| `nbody` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 12357.692 | 1.0147 |
| `nbody` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 11838.926 | 1.0008 |
| `nbody` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 12130.545 | 1.0355 |
| `nbody` | all thirteen cells | `rust.native` | 11099.835 | 1.0666 |
| `safe_record_array` | native, default flags: NURL / C / Rust | `c.native` | 22717.912 | 1.0445 |
| `safe_record_array` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 21939.044 | 1.0247 |
| `safe_record_array` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 22717.912 | 1.0443 |
| `safe_record_array` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 28379.374 | 1.0151 |
| `safe_record_array` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 30201.644 | 1.0021 |
| `safe_record_array` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 31210.910 | 1.0156 |
| `safe_record_array` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 28808.915 | 1.0506 |
| `safe_record_array` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 28379.374 | 1.0642 |
| `safe_record_array` | all thirteen cells | `nurl.native.march-native` | 21939.044 | 1.0247 |
| `payload_state_machine` | native, default flags: NURL / C / Rust | `c.native` | 30547.561 | 1.0038 |
| `payload_state_machine` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 30313.241 | 1.0116 |
| `payload_state_machine` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 30547.561 | 1.0038 |
| `payload_state_machine` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 44248.067 | 1.0040 |
| `payload_state_machine` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 43598.328 | 1.0293 |
| `payload_state_machine` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 76908.828 | 1.0135 |
| `payload_state_machine` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 43598.328 | 1.0190 |
| `payload_state_machine` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 44248.067 | 1.0142 |
| `payload_state_machine` | all thirteen cells | `c.native.march-native` | 30313.241 | 1.0077 |
| `captured_closure_queue` | native, default flags: NURL / C / Rust | `nurl.native` | 36712.702 | 1.0139 |
| `captured_closure_queue` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 36414.479 | 1.0225 |
| `captured_closure_queue` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 36845.912 | 1.0102 |
| `captured_closure_queue` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 53223.046 | 1.0720 |
| `captured_closure_queue` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 57998.162 | 1.0454 |
| `captured_closure_queue` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 53223.046 | 1.1392 |
| `captured_closure_queue` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 57054.426 | 1.0165 |
| `captured_closure_queue` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 57075.185 | 1.0865 |
| `captured_closure_queue` | all thirteen cells | `nurl.native.march-native` | 36414.479 | 1.0082 |
| `dynamic_method_mix` | native, default flags: NURL / C / Rust | `nurl.native` | 49632.293 | 1.0792 |
| `dynamic_method_mix` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 48190.183 | 1.2575 |
| `dynamic_method_mix` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 49439.207 | 1.0834 |
| `dynamic_method_mix` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 79448.908 | 1.0294 |
| `dynamic_method_mix` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 95563.688 | 1.0170 |
| `dynamic_method_mix` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 86386.619 | 1.1062 |
| `dynamic_method_mix` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 79448.908 | 1.2233 |
| `dynamic_method_mix` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 81786.377 | 1.2617 |
| `dynamic_method_mix` | all thirteen cells | `c.native.march-native` | 48190.183 | 1.0259 |
| `csv_table_pipeline` | native, default flags: NURL / C / Rust | `nurl.native` | 32686.223 | 1.0782 |
| `csv_table_pipeline` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 32937.932 | 1.0728 |
| `csv_table_pipeline` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 32717.761 | 1.0771 |
| `csv_table_pipeline` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 55400.133 | 1.0525 |
| `csv_table_pipeline` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 53876.397 | 1.0174 |
| `csv_table_pipeline` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 68407.405 | 1.0647 |
| `csv_table_pipeline` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 54815.582 | 1.0637 |
| `csv_table_pipeline` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 53876.397 | 1.0283 |
| `csv_table_pipeline` | all thirteen cells | `nurl.native` | 32686.223 | 1.0010 |
| `chacha20` | native, default flags: NURL / C / Rust | `nurl.native` | 1204.049 | 10.1294 |
| `chacha20` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 1367.473 | 8.3876 |
| `chacha20` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 5644.056 | 2.1609 |
| `chacha20` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 11473.078 | 1.2695 |
| `chacha20` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 11026.469 | 1.3328 |
| `chacha20` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 11026.469 | 1.0405 |
| `chacha20` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 14728.024 | 1.0501 |
| `chacha20` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 14565.462 | 1.0090 |
| `chacha20` | all thirteen cells | `nurl.native` | 1204.049 | 1.1357 |
| `poly1305` | native, default flags: NURL / C / Rust | `nurl.native` | 3415.533 | 2.7452 |
| `poly1305` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 3395.680 | 2.5474 |
| `poly1305` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 9008.726 | 1.0408 |
| `poly1305` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 31697.243 | 1.0466 |
| `poly1305` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 22313.191 | 1.0301 |
| `poly1305` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 26859.941 | 1.2351 |
| `poly1305` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 22313.191 | 1.4206 |
| `poly1305` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 22984.541 | 1.6334 |
| `poly1305` | all thirteen cells | `nurl.native.march-native` | 3395.680 | 1.0058 |
| `blake2b` | native, default flags: NURL / C / Rust | `nurl.native` | 11994.251 | 1.7865 |
| `blake2b` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 11745.586 | 1.7383 |
| `blake2b` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 11992.283 | 1.7868 |
| `blake2b` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 13991.408 | 1.6581 |
| `blake2b` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 14896.017 | 1.5969 |
| `blake2b` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 13991.408 | 1.0647 |
| `blake2b` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 23198.702 | 1.0254 |
| `blake2b` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 27511.566 | 1.0939 |
| `blake2b` | all thirteen cells | `nurl.native.march-native` | 11745.586 | 1.0210 |
| `sha512` | native, default flags: NURL / C / Rust | `nurl.native` | 14139.182 | 1.1202 |
| `sha512` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 12827.267 | 1.0411 |
| `sha512` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 14159.983 | 1.1186 |
| `sha512` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 17174.653 | 1.0686 |
| `sha512` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 17626.464 | 1.1277 |
| `sha512` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 17174.653 | 1.0263 |
| `sha512` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 18438.139 | 1.0895 |
| `sha512` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 18352.098 | 1.0831 |
| `sha512` | all thirteen cells | `rust.native.march-native` | 12827.267 | 1.0411 |
| `x25519` | native, default flags: NURL / C / Rust | `nurl.native` | 13833.021 | 1.6526 |
| `x25519` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 14134.692 | 1.5906 |
| `x25519` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 17274.194 | 1.3234 |
| `x25519` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 112646.680 | 1.2367 |
| `x25519` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 61260.769 | 1.0042 |
| `x25519` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 62650.273 | 1.7980 |
| `x25519` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 61517.197 | 2.2645 |
| `x25519` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 61260.769 | 2.9529 |
| `x25519` | all thirteen cells | `nurl.native` | 13833.021 | 1.0218 |

## Per benchmark

Wall and CPU in ms; `× fastest`: median wall ÷ the row's lowest median wall; peak
RSS: median over the timed runs; floor: median wall of the same cell built from the
empty program, measured in the same rounds.

### `lcg`

20M-step 64-bit LCG + xorshift. Part 12 (`intel-avx512ifma-vaes-sha-adx`). Output: `3091211205866336910`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 20036.378 | 19889.231 | 20122.062 | 1.0005 | 20035.467 | 1388 | 0.685 |
| `nurl.native.dispatch-off` | ok | 10 | 20051.199 | 19917.007 | 20076.488 | 1.0013 | 20049.867 | 1414 | 0.664 |
| `nurl.native.march-native` | ok | 10 | 20039.642 | 19918.921 | 20125.153 | 1.0007 | 20037.302 | 1416 | 0.687 |
| `c.native` | ok | 10 | 20037.966 | 19896.206 | 20058.532 | 1.0006 | 20036.298 | 1816 | 0.705 |
| `c.native.march-native` | ok | 10 | 20043.597 | 19888.833 | 20110.361 | 1.0009 | 20042.422 | 1780 | 0.719 |
| `rust.native` | ok | 10 | 20047.368 | 19877.116 | 20116.001 | 1.0011 | 20046.247 | 2108 | 0.875 |
| `rust.native.march-native` | ok | 10 | 20033.672 | 19952.843 | 20081.503 | 1.0004 | 20035.535 | 2150 | 0.894 |
| `nurl.wasm.wasmtime` | ok | 10 | 20067.954 | 19907.982 | 20157.512 | 1.0021 | 20093.851 | 42192 | 9.116 |
| `nurl.wasm.nwasm` | ok | 10 | 20025.650 | 19953.272 | 20090.588 | 1.0000 | 20023.773 | 4424 | 2.450 |
| `c.wasm.wasmtime` | ok | 10 | 20071.320 | 19926.908 | 20124.495 | 1.0023 | 20088.696 | 43662 | 5.989 |
| `c.wasm.nwasm` | ok | 10 | 20058.580 | 19923.976 | 20093.693 | 1.0016 | 20057.777 | 6308 | 1.699 |
| `rust.wasm.wasmtime` | ok | 10 | 20076.927 | 19918.829 | 20159.208 | 1.0026 | 20151.326 | 40428 | 32.479 |
| `rust.wasm.nwasm` | ok | 10 | 20048.971 | 19912.915 | 20081.353 | 1.0012 | 20047.574 | 6890 | 3.254 |

### `packet_classifier`

25M unpredictable branches. Part 15 (`intel-avx512ifma-vaes-sha-adx`). Output: `3803536411`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 25566.318 | 25545.157 | 25660.691 | 1.3145 | 25565.524 | 1416 | 0.707 |
| `nurl.native.dispatch-off` | ok | 10 | 25571.421 | 25537.883 | 25649.316 | 1.3148 | 25570.236 | 1416 | 0.680 |
| `nurl.native.march-native` | ok | 10 | 28538.710 | 28516.972 | 28593.033 | 1.4674 | 28537.701 | 1416 | 0.694 |
| `c.native` | ok | 10 | 27394.071 | 27357.067 | 27426.903 | 1.4085 | 27392.967 | 1704 | 0.592 |
| `c.native.march-native` | ok | 10 | 27772.767 | 27751.192 | 27811.142 | 1.4280 | 27771.872 | 1706 | 0.627 |
| `rust.native` | ok | 10 | 27402.071 | 27351.472 | 27445.495 | 1.4089 | 27400.927 | 2038 | 0.861 |
| `rust.native.march-native` | ok | 10 | 27773.882 | 27751.635 | 27807.331 | 1.4280 | 27772.667 | 2156 | 0.770 |
| `nurl.wasm.wasmtime` | ok | 10 | 19718.605 | 19691.808 | 19745.996 | 1.0139 | 19733.800 | 43390 | 7.347 |
| `nurl.wasm.nwasm` | ok | 10 | 19448.927 | 19422.549 | 19491.329 | 1.0000 | 19448.010 | 4398 | 1.826 |
| `c.wasm.wasmtime` | ok | 10 | 19740.908 | 19722.001 | 19777.591 | 1.0150 | 19753.145 | 40562 | 4.409 |
| `c.wasm.nwasm` | ok | 10 | 19457.688 | 19430.119 | 19533.758 | 1.0005 | 19456.982 | 6310 | 1.495 |
| `rust.wasm.wasmtime` | ok | 10 | 20529.500 | 20500.632 | 20627.270 | 1.0556 | 20581.281 | 40734 | 24.472 |
| `rust.wasm.nwasm` | ok | 10 | 19474.700 | 19430.670 | 19548.498 | 1.0013 | 19473.666 | 6948 | 2.449 |

### `ring_write`

20M ring-buffer stores. Part 19 (`intel-avx512ifma-vaes-sha-adx`). Output: `3174345333472594499`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 16960.306 | 16927.807 | 16992.516 | 1.0737 | 16959.489 | 1416 | 0.722 |
| `nurl.native.dispatch-off` | ok | 10 | 16970.212 | 16921.890 | 17026.108 | 1.0743 | 16969.434 | 1416 | 0.702 |
| `nurl.native.march-native` | ok | 10 | 15796.407 | 15768.701 | 15815.751 | 1.0000 | 15795.718 | 1416 | 0.706 |
| `c.native` | ok | 10 | 17219.239 | 17191.413 | 17270.255 | 1.0901 | 17218.410 | 1760 | 0.582 |
| `c.native.march-native` | ok | 10 | 16667.527 | 16595.112 | 16697.040 | 1.0551 | 16666.476 | 1758 | 0.711 |
| `rust.native` | ok | 10 | 16923.909 | 16891.593 | 16958.273 | 1.0714 | 16922.934 | 2078 | 0.867 |
| `rust.native.march-native` | ok | 10 | 16583.500 | 16549.287 | 16605.259 | 1.0498 | 16582.438 | 2246 | 0.781 |
| `nurl.wasm.wasmtime` | ok | 10 | 20789.514 | 20755.118 | 20972.235 | 1.3161 | 20808.651 | 43984 | 7.103 |
| `nurl.wasm.nwasm` | ok | 10 | 18025.760 | 18011.810 | 18096.898 | 1.1411 | 18024.535 | 4412 | 1.823 |
| `c.wasm.wasmtime` | ok | 10 | 20780.948 | 20739.513 | 20835.596 | 1.3155 | 20793.348 | 43432 | 4.481 |
| `c.wasm.nwasm` | ok | 10 | 17662.641 | 17592.543 | 17704.357 | 1.1181 | 17661.755 | 6310 | 1.415 |
| `rust.wasm.wasmtime` | ok | 10 | 20780.471 | 20745.573 | 20822.780 | 1.3155 | 20832.622 | 42096 | 25.458 |
| `rust.wasm.nwasm` | ok | 10 | 17682.801 | 17605.429 | 17721.160 | 1.1194 | 17682.125 | 6868 | 2.614 |

### `histogram_bins`

20M binned increments. Part 10 (`amd-avx512ifma-vaes-sha-adx`). Output: `7982487919`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 16555.322 | 16552.605 | 16561.649 | 1.0119 | 16554.503 | 1416 | 0.621 |
| `nurl.native.dispatch-off` | ok | 10 | 16555.357 | 16550.157 | 16564.046 | 1.0119 | 16554.423 | 1408 | 0.600 |
| `nurl.native.march-native` | ok | 10 | 16360.056 | 16358.134 | 16368.097 | 1.0000 | 16358.933 | 1416 | 0.623 |
| `c.native` | ok | 10 | 16554.013 | 16550.917 | 16565.194 | 1.0119 | 16553.096 | 1702 | 0.699 |
| `c.native.march-native` | ok | 10 | 16360.526 | 16358.234 | 16372.546 | 1.0000 | 16359.633 | 1698 | 0.652 |
| `rust.native` | ok | 10 | 16553.983 | 16550.400 | 16555.756 | 1.0119 | 16553.221 | 2168 | 0.835 |
| `rust.native.march-native` | ok | 10 | 16361.776 | 16359.075 | 16373.484 | 1.0001 | 16360.811 | 2138 | 0.840 |
| `nurl.wasm.wasmtime` | ok | 10 | 21648.379 | 21641.384 | 27195.093 | 1.3232 | 21667.185 | 44082 | 7.837 |
| `nurl.wasm.nwasm` | ok | 10 | 17010.532 | 17008.918 | 17023.323 | 1.0398 | 17009.822 | 4400 | 2.182 |
| `c.wasm.wasmtime` | ok | 10 | 19758.059 | 19750.381 | 19776.888 | 1.2077 | 19769.558 | 40394 | 4.708 |
| `c.wasm.nwasm` | ok | 10 | 17405.182 | 17389.867 | 17422.108 | 1.0639 | 17403.869 | 6312 | 1.774 |
| `rust.wasm.wasmtime` | ok | 10 | 20910.071 | 20862.419 | 20956.404 | 1.2781 | 20968.236 | 40502 | 26.346 |
| `rust.wasm.nwasm` | ok | 10 | 17015.627 | 17010.934 | 17028.452 | 1.0401 | 17013.891 | 6988 | 3.049 |

### `prefix_scan`

1M 16-wide prefix scans. Part 18 (`amd-avx512ifma-vaes-sha-adx`). Output: `3395853589`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 7445.278 | 7328.145 | 7580.615 | 3.8130 | 7444.577 | 1414 | 0.616 |
| `nurl.native.dispatch-off` | ok | 10 | 7491.706 | 7236.099 | 7611.505 | 3.8367 | 7491.244 | 1416 | 0.602 |
| `nurl.native.march-native` | ok | 10 | 7525.256 | 7320.436 | 7625.499 | 3.8539 | 7524.806 | 1416 | 0.634 |
| `c.native` | ok | 10 | 7469.917 | 7188.506 | 7571.655 | 3.8256 | 7469.498 | 1700 | 0.650 |
| `c.native.march-native` | ok | 10 | 7459.114 | 7305.147 | 7596.006 | 3.8200 | 7458.690 | 1798 | 0.664 |
| `rust.native` | ok | 10 | 7475.454 | 7243.064 | 7566.617 | 3.8284 | 7474.943 | 2064 | 0.840 |
| `rust.native.march-native` | ok | 10 | 7464.662 | 7326.322 | 7604.834 | 3.8229 | 7464.241 | 2038 | 0.865 |
| `nurl.wasm.wasmtime` | ok | 10 | 2107.442 | 2043.865 | 2233.454 | 1.0793 | 2123.489 | 41154 | 7.017 |
| `nurl.wasm.nwasm` | ok | 10 | 1952.625 | 1911.652 | 2012.120 | 1.0000 | 1952.428 | 4394 | 2.153 |
| `c.wasm.wasmtime` | ok | 10 | 2376.430 | 2306.585 | 2426.528 | 1.2170 | 2387.128 | 43602 | 4.514 |
| `c.wasm.nwasm` | ok | 10 | 2077.909 | 1962.706 | 2109.496 | 1.0642 | 2077.688 | 6286 | 1.530 |
| `rust.wasm.wasmtime` | ok | 10 | 2117.927 | 2070.145 | 2182.695 | 1.0847 | 2163.069 | 42224 | 22.217 |
| `rust.wasm.nwasm` | ok | 10 | 1954.660 | 1914.491 | 1981.590 | 1.0010 | 1954.423 | 6952 | 2.875 |

### `binary_search`

5M lower-bound searches. Part 0 (`amd-avx2-vaes-sha-adx`). Output: `904118933`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 17849.373 | 17789.702 | 18015.510 | 1.1903 | 17848.163 | 1416 | 0.722 |
| `nurl.native.dispatch-off` | ok | 10 | 17827.958 | 17782.314 | 18209.535 | 1.1889 | 17826.853 | 1416 | 0.748 |
| `nurl.native.march-native` | ok | 10 | 14995.311 | 14758.672 | 15887.440 | 1.0000 | 14994.442 | 1416 | 0.767 |
| `c.native` | ok | 10 | 17835.203 | 17788.401 | 17882.333 | 1.1894 | 17833.406 | 1806 | 0.800 |
| `c.native.march-native` | ok | 10 | 17847.483 | 17683.452 | 18203.679 | 1.1902 | 17846.293 | 1768 | 0.778 |
| `rust.native` | ok | 10 | 18249.369 | 18139.219 | 18299.046 | 1.2170 | 18248.073 | 2080 | 0.996 |
| `rust.native.march-native` | ok | 10 | 17854.976 | 17526.360 | 17993.626 | 1.1907 | 17852.962 | 2172 | 1.019 |
| `nurl.wasm.wasmtime` | ok | 10 | 28676.587 | 28655.270 | 28716.014 | 1.9124 | 28703.105 | 40832 | 10.641 |
| `nurl.wasm.nwasm` | ok | 10 | 24045.851 | 24027.504 | 24458.963 | 1.6036 | 24043.987 | 4392 | 3.016 |
| `c.wasm.wasmtime` | ok | 10 | 30028.531 | 30001.603 | 30073.607 | 2.0025 | 30044.308 | 41896 | 6.581 |
| `c.wasm.nwasm` | ok | 10 | 24334.301 | 24302.567 | 24370.710 | 1.6228 | 24332.686 | 6328 | 2.235 |
| `rust.wasm.wasmtime` | ok | 10 | 29597.337 | 29556.246 | 29633.950 | 1.9738 | 29669.715 | 41168 | 33.706 |
| `rust.wasm.nwasm` | ok | 10 | 25659.360 | 25647.824 | 25744.577 | 1.7112 | 25657.616 | 6944 | 4.773 |

### `sort_window`

2M 8-element bubble sorts. Part 23 (`amd-avx2-vaes-sha-adx`). Output: `3475051954`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 12768.268 | 12750.365 | 12790.638 | 1.0256 | 12767.085 | 1416 | 0.803 |
| `nurl.native.dispatch-off` | ok | 10 | 12759.887 | 12748.212 | 12792.201 | 1.0250 | 12759.039 | 1414 | 0.780 |
| `nurl.native.march-native` | ok | 10 | 12449.897 | 12445.020 | 12488.273 | 1.0001 | 12448.828 | 1388 | 0.767 |
| `c.native` | ok | 10 | 33536.492 | 33485.562 | 33659.599 | 2.6939 | 33534.113 | 1804 | 0.817 |
| `c.native.march-native` | ok | 10 | 34171.412 | 33969.092 | 34659.825 | 2.7449 | 34168.886 | 1804 | 0.874 |
| `rust.native` | ok | 10 | 12449.898 | 12439.920 | 12465.571 | 1.0001 | 12448.862 | 2074 | 1.033 |
| `rust.native.march-native` | ok | 10 | 12449.055 | 12441.368 | 12469.074 | 1.0000 | 12448.032 | 2158 | 1.079 |
| `nurl.wasm.wasmtime` | ok | 10 | 19292.344 | 19148.875 | 19361.636 | 1.5497 | 19319.482 | 40970 | 11.075 |
| `nurl.wasm.nwasm` | ok | 10 | 22160.624 | 22101.744 | 22203.238 | 1.7801 | 22158.886 | 4394 | 2.901 |
| `c.wasm.wasmtime` | ok | 10 | 14777.836 | 14767.996 | 14796.082 | 1.1871 | 14796.187 | 43008 | 5.783 |
| `c.wasm.nwasm` | ok | 10 | 21161.556 | 21111.606 | 21257.080 | 1.6999 | 21159.162 | 6314 | 2.201 |
| `rust.wasm.wasmtime` | ok | 10 | 14361.071 | 14352.397 | 14387.394 | 1.1536 | 14435.444 | 43688 | 34.788 |
| `rust.wasm.nwasm` | ok | 10 | 20158.578 | 20140.605 | 20188.248 | 1.6193 | 20156.376 | 7016 | 4.620 |

### `bloom_filter`

4M Bloom-filter queries. Part 2 (`amd-avx512ifma-vaes-sha-adx`). Output: `1176287396`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 6027.821 | 6008.329 | 6041.957 | 1.1266 | 6027.350 | 1416 | 0.616 |
| `nurl.native.dispatch-off` | ok | 10 | 6026.478 | 6006.825 | 6057.535 | 1.1263 | 6025.987 | 1416 | 0.602 |
| `nurl.native.march-native` | ok | 10 | 6020.786 | 5988.209 | 6043.046 | 1.1253 | 6020.334 | 1416 | 0.606 |
| `c.native` | ok | 10 | 7240.579 | 7220.864 | 7253.264 | 1.3532 | 7240.135 | 1796 | 0.649 |
| `c.native.march-native` | ok | 10 | 5939.432 | 5917.468 | 6016.621 | 1.1101 | 5938.628 | 1762 | 0.654 |
| `rust.native` | ok | 10 | 7239.584 | 7221.535 | 7250.384 | 1.3530 | 7239.128 | 2090 | 0.832 |
| `rust.native.march-native` | ok | 10 | 5744.972 | 5729.445 | 5786.826 | 1.0737 | 5744.496 | 2134 | 0.895 |
| `nurl.wasm.wasmtime` | ok | 10 | 6613.596 | 6583.271 | 6639.305 | 1.2361 | 6634.106 | 41904 | 8.181 |
| `nurl.wasm.nwasm` | ok | 10 | 5350.572 | 5320.042 | 5377.876 | 1.0000 | 5350.124 | 4386 | 2.195 |
| `c.wasm.wasmtime` | ok | 10 | 6858.019 | 6827.176 | 6899.717 | 1.2817 | 6872.411 | 40356 | 4.812 |
| `c.wasm.nwasm` | ok | 10 | 5395.841 | 5377.418 | 5412.921 | 1.0085 | 5395.435 | 6296 | 1.645 |
| `rust.wasm.wasmtime` | ok | 10 | 6436.721 | 6400.134 | 6466.824 | 1.2030 | 6492.678 | 40486 | 26.386 |
| `rust.wasm.nwasm` | ok | 10 | 5420.776 | 5407.615 | 5458.060 | 1.0131 | 5420.318 | 6948 | 3.026 |

### `hash_join`

5M hash-table probes. Part 9 (`amd-avx2-vaes-sha-adx`). Output: `0`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 12511.880 | 12483.102 | 12554.530 | 1.0000 | 12509.632 | 1424 | 0.769 |
| `nurl.native.dispatch-off` | ok | 10 | 12512.416 | 12494.441 | 12604.001 | 1.0000 | 12511.411 | 1406 | 0.724 |
| `nurl.native.march-native` | ok | 10 | 14171.816 | 14130.837 | 14447.987 | 1.1327 | 14171.064 | 1420 | 0.760 |
| `c.native` | ok | 10 | 13928.322 | 13887.930 | 14143.034 | 1.1132 | 13927.137 | 1824 | 0.815 |
| `c.native.march-native` | ok | 10 | 13511.355 | 13481.514 | 13544.629 | 1.0799 | 13508.991 | 1700 | 0.761 |
| `rust.native` | ok | 10 | 14008.164 | 13983.753 | 14361.109 | 1.1196 | 14004.827 | 2194 | 0.968 |
| `rust.native.march-native` | ok | 10 | 13537.406 | 13515.780 | 13558.633 | 1.0820 | 13536.248 | 2148 | 0.961 |
| `nurl.wasm.wasmtime` | ok | 10 | 20713.060 | 20675.286 | 20887.516 | 1.6555 | 20740.841 | 42826 | 10.445 |
| `nurl.wasm.nwasm` | ok | 10 | 18433.046 | 18413.163 | 18521.210 | 1.4732 | 18431.397 | 4676 | 2.869 |
| `c.wasm.wasmtime` | ok | 10 | 18595.753 | 18553.339 | 18635.991 | 1.4862 | 18614.309 | 43832 | 5.593 |
| `c.wasm.nwasm` | ok | 10 | 19038.823 | 19009.282 | 19100.456 | 1.5217 | 19037.637 | 6402 | 2.249 |
| `rust.wasm.wasmtime` | ok | 10 | 20492.027 | 20450.723 | 20537.685 | 1.6378 | 20569.531 | 40740 | 34.223 |
| `rust.wasm.nwasm` | ok | 10 | 18815.822 | 18782.422 | 18878.780 | 1.5038 | 18813.678 | 6954 | 4.732 |

### `sieve`

Sieve of Eratosthenes to 10M. Part 22 (`intel-avx512ifma-vaes-sha-adx`). Output: `332289500`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 16180.142 | 15969.374 | 16841.362 | 1.0777 | 16179.430 | 11272 | 0.640 |
| `nurl.native.dispatch-off` | ok | 10 | 16447.252 | 16024.596 | 16783.531 | 1.0955 | 16446.339 | 11116 | 0.613 |
| `nurl.native.march-native` | ok | 10 | 15012.997 | 14732.772 | 15395.717 | 1.0000 | 15012.263 | 11270 | 0.632 |
| `c.native` | ok | 10 | 16554.561 | 16199.086 | 17096.858 | 1.1027 | 16553.857 | 11506 | 0.628 |
| `c.native.march-native` | ok | 10 | 15071.547 | 14735.632 | 15452.243 | 1.0039 | 15070.585 | 11532 | 0.653 |
| `rust.native` | ok | 10 | 16122.437 | 15953.141 | 16770.628 | 1.0739 | 16121.550 | 11856 | 0.774 |
| `rust.native.march-native` | ok | 10 | 15051.997 | 14722.516 | 15426.251 | 1.0026 | 15051.175 | 11866 | 0.820 |
| `nurl.wasm.wasmtime` | ok | 10 | 17780.592 | 17247.099 | 18304.708 | 1.1843 | 17801.404 | 51840 | 7.811 |
| `nurl.wasm.nwasm` | ok | 10 | 18790.503 | 18470.048 | 19440.552 | 1.2516 | 18789.402 | 14156 | 2.338 |
| `c.wasm.wasmtime` | ok | 10 | 19891.199 | 19620.264 | 20629.389 | 1.3249 | 19907.897 | 51960 | 4.949 |
| `c.wasm.nwasm` | ok | 10 | 19079.322 | 18813.265 | 19795.646 | 1.2709 | 19078.339 | 16050 | 1.614 |
| `rust.wasm.wasmtime` | ok | 10 | 18849.460 | 18452.262 | 19491.369 | 1.2555 | 18913.201 | 50228 | 29.509 |
| `rust.wasm.nwasm` | ok | 10 | 17440.229 | 17192.575 | 18092.208 | 1.1617 | 17438.558 | 16672 | 3.011 |

### `fib`

Recursive fib(35). Part 8 (`amd-avx512ifma-vaes-sha-adx`). Output: `4613732500`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 10111.351 | 10102.799 | 10136.167 | 1.0004 | 10110.571 | 1416 | 0.694 |
| `nurl.native.dispatch-off` | ok | 10 | 10115.106 | 10104.599 | 10129.630 | 1.0007 | 10114.320 | 1416 | 0.669 |
| `nurl.native.march-native` | ok | 10 | 10107.744 | 10104.335 | 10128.494 | 1.0000 | 10106.921 | 1412 | 0.662 |
| `c.native` | ok | 10 | 10596.041 | 10587.659 | 10613.630 | 1.0483 | 10593.333 | 1700 | 0.666 |
| `c.native.march-native` | ok | 10 | 10603.116 | 10586.793 | 10621.199 | 1.0490 | 10602.290 | 1696 | 0.713 |
| `rust.native` | ok | 10 | 12149.527 | 12141.334 | 12186.215 | 1.2020 | 12148.515 | 2158 | 0.901 |
| `rust.native.march-native` | ok | 10 | 12146.026 | 12138.876 | 12164.334 | 1.2017 | 12145.097 | 2028 | 0.975 |
| `nurl.wasm.wasmtime` | ok | 10 | 16764.612 | 16746.406 | 16787.918 | 1.6586 | 16784.403 | 43390 | 8.860 |
| `nurl.wasm.nwasm` | ok | 10 | 11752.500 | 11740.659 | 11781.534 | 1.1627 | 11751.818 | 4432 | 2.415 |
| `c.wasm.wasmtime` | ok | 10 | 15941.101 | 15928.194 | 15963.082 | 1.5771 | 15953.505 | 43312 | 5.609 |
| `c.wasm.nwasm` | ok | 10 | 11753.816 | 11740.109 | 14986.928 | 1.1629 | 11753.057 | 6326 | 1.646 |
| `rust.wasm.wasmtime` | ok | 10 | 15525.847 | 15493.137 | 15540.637 | 1.5360 | 15582.122 | 40552 | 26.297 |
| `rust.wasm.nwasm` | ok | 10 | 11408.145 | 11385.498 | 11420.958 | 1.1287 | 11407.361 | 6950 | 3.265 |

### `collatz`

Longest Collatz chain below 100k. Part 5 (`intel-avx512ifma-vaes-sha-adx`). Output: `744`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 11726.006 | 11628.044 | 11802.812 | 1.0431 | 11724.493 | 1402 | 0.659 |
| `nurl.native.dispatch-off` | ok | 10 | 11666.435 | 11593.549 | 11787.214 | 1.0378 | 11665.893 | 1416 | 0.648 |
| `nurl.native.march-native` | ok | 10 | 11282.938 | 11149.489 | 11360.417 | 1.0037 | 11282.314 | 1402 | 0.655 |
| `c.native` | ok | 10 | 11738.577 | 11617.266 | 11821.753 | 1.0443 | 11737.730 | 1714 | 0.665 |
| `c.native.march-native` | ok | 10 | 11241.154 | 11206.759 | 11355.610 | 1.0000 | 11240.522 | 1694 | 0.710 |
| `rust.native` | ok | 10 | 11680.484 | 11592.102 | 11800.488 | 1.0391 | 11679.274 | 2110 | 0.838 |
| `rust.native.march-native` | ok | 10 | 11293.521 | 11180.317 | 11391.548 | 1.0047 | 11292.878 | 2122 | 0.883 |
| `nurl.wasm.wasmtime` | ok | 10 | 14652.473 | 14463.732 | 14814.333 | 1.3035 | 14677.474 | 44038 | 9.717 |
| `nurl.wasm.nwasm` | ok | 10 | 13753.574 | 13565.034 | 14045.764 | 1.2235 | 13752.425 | 4410 | 2.537 |
| `c.wasm.wasmtime` | ok | 10 | 14647.666 | 14541.439 | 14791.641 | 1.3030 | 14664.200 | 40468 | 5.514 |
| `c.wasm.nwasm` | ok | 10 | 13288.322 | 13166.687 | 13457.312 | 1.1821 | 13287.682 | 6308 | 1.703 |
| `rust.wasm.wasmtime` | ok | 10 | 14700.819 | 14590.868 | 14840.066 | 1.3078 | 14769.834 | 42306 | 32.942 |
| `rust.wasm.nwasm` | ok | 10 | 12999.022 | 12839.515 | 13089.258 | 1.1564 | 12998.481 | 6856 | 3.424 |

### `matmul`

256x256 integer matrix product. Part 13 (`amd-avx2-vaes-sha-adx`). Output: `196607939`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 15474.845 | 15435.496 | 15538.949 | 1.4179 | 15474.071 | 2950 | 0.804 |
| `nurl.native.dispatch-off` | ok | 10 | 15458.390 | 15408.702 | 15519.465 | 1.4164 | 15456.413 | 2952 | 0.780 |
| `nurl.native.march-native` | ok | 10 | 17835.577 | 17683.954 | 18180.988 | 1.6342 | 17834.637 | 2874 | 0.800 |
| `c.native` | ok | 10 | 15508.687 | 15393.448 | 15571.862 | 1.4210 | 15507.631 | 3330 | 0.795 |
| `c.native.march-native` | ok | 10 | 17905.527 | 17770.092 | 18165.886 | 1.6406 | 17903.484 | 3206 | 0.790 |
| `rust.native` | ok | 10 | 15435.204 | 15408.655 | 15476.197 | 1.4143 | 15434.249 | 3590 | 1.022 |
| `rust.native.march-native` | ok | 10 | 17931.313 | 17756.467 | 18003.161 | 1.6430 | 17929.591 | 3670 | 1.041 |
| `nurl.wasm.wasmtime` | ok | 10 | 14793.655 | 14739.587 | 14858.824 | 1.3555 | 14821.736 | 42508 | 10.055 |
| `nurl.wasm.nwasm` | ok | 10 | 13032.502 | 12968.045 | 13110.647 | 1.1941 | 13030.938 | 5990 | 3.103 |
| `c.wasm.wasmtime` | ok | 10 | 13055.700 | 12979.450 | 13079.317 | 1.1963 | 13073.629 | 44804 | 6.139 |
| `c.wasm.nwasm` | ok | 10 | 10913.682 | 10887.133 | 10997.467 | 1.0000 | 10911.825 | 7882 | 2.242 |
| `rust.wasm.wasmtime` | ok | 10 | 12151.031 | 12103.572 | 12210.063 | 1.1134 | 12228.414 | 43824 | 35.666 |
| `rust.wasm.nwasm` | ok | 10 | 11259.062 | 11230.613 | 12517.007 | 1.0316 | 11257.847 | 8416 | 4.688 |

### `json_parse`

20 parses of a 64 KB document. Part 11 (`amd-avx2-vaes-sha-adx`). Output: `10000`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 2105.783 | 2074.115 | 2133.206 | 1.0036 | 2105.091 | 2080 | 0.771 |
| `nurl.native.dispatch-off` | ok | 10 | 2102.140 | 2092.540 | 2221.395 | 1.0018 | 2101.916 | 2080 | 0.706 |
| `nurl.native.march-native` | ok | 10 | 2098.323 | 2071.913 | 2119.500 | 1.0000 | 2098.074 | 2144 | 0.714 |
| `c.native` | ok | 10 | 4766.416 | 4703.801 | 4791.032 | 2.2715 | 4766.062 | 2210 | 0.741 |
| `c.native.march-native` | ok | 10 | 4779.559 | 4714.933 | 4796.921 | 2.2778 | 4779.164 | 2208 | 0.787 |
| `rust.native` | ok | 10 | 7077.278 | 7019.324 | 7701.115 | 3.3728 | 7076.168 | 2768 | 0.978 |
| `rust.native.march-native` | ok | 10 | 7026.174 | 6930.441 | 7136.618 | 3.3485 | 7025.584 | 2776 | 1.061 |
| `nurl.wasm.wasmtime` | ok | 10 | 5337.332 | 5304.597 | 5832.240 | 2.5436 | 5402.840 | 44400 | 10.652 |
| `nurl.wasm.nwasm` | ok | 10 | 5812.513 | 5779.333 | 5875.834 | 2.7701 | 5811.967 | 6622 | 2.706 |
| `c.wasm.wasmtime` | ok | 10 | 2978.331 | 2911.270 | 3021.043 | 1.4194 | 3017.674 | 44248 | 5.561 |
| `c.wasm.nwasm` | ok | 10 | 2978.919 | 2969.214 | 3006.266 | 1.4197 | 2978.190 | 7298 | 2.209 |
| `rust.wasm.wasmtime` | ok | 10 | 5378.226 | 5353.903 | 5528.134 | 2.5631 | 5485.771 | 44918 | 32.673 |
| `rust.wasm.nwasm` | ok | 10 | 6754.543 | 6646.374 | 7424.346 | 3.2190 | 6753.655 | 7916 | 4.287 |

### `nbody`

500k n-body integration steps. Part 14 (`intel-avx512ifma-vaes-sha-adx`). Output: `4595257639126130921`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 12071.780 | 12038.247 | 12099.235 | 1.0876 | 12070.968 | 1416 | 0.696 |
| `nurl.native.dispatch-off` | ok | 10 | 12067.825 | 12057.040 | 12090.731 | 1.0872 | 12067.124 | 1388 | 0.672 |
| `nurl.native.march-native` | ok | 10 | 14053.326 | 13946.286 | 14250.987 | 1.2661 | 14052.601 | 1402 | 0.711 |
| `c.native` | ok | 10 | 12600.878 | 12581.240 | 12634.238 | 1.1352 | 12600.429 | 1716 | 0.569 |
| `c.native.march-native` | ok | 10 | 14083.689 | 13927.480 | 14137.479 | 1.2688 | 14082.803 | 1812 | 0.701 |
| `rust.native` | ok | 10 | 11099.835 | 11032.891 | 11132.092 | 1.0000 | 11099.092 | 2062 | 0.766 |
| `rust.native.march-native` | ok | 10 | 11901.378 | 11338.019 | 11954.543 | 1.0722 | 11900.588 | 2138 | 0.835 |
| `nurl.wasm.wasmtime` | ok | 10 | 12357.692 | 12330.031 | 12379.461 | 1.1133 | 12378.183 | 42136 | 7.518 |
| `nurl.wasm.nwasm` | ok | 10 | 12539.385 | 12519.470 | 12606.356 | 1.1297 | 12538.631 | 4512 | 2.203 |
| `c.wasm.wasmtime` | ok | 10 | 11838.926 | 11764.247 | 11881.469 | 1.0666 | 11853.396 | 43766 | 5.116 |
| `c.wasm.nwasm` | ok | 10 | 11848.013 | 11837.654 | 11876.130 | 1.0674 | 11847.316 | 6384 | 1.436 |
| `rust.wasm.wasmtime` | ok | 10 | 12130.545 | 11872.271 | 12182.809 | 1.0929 | 12182.594 | 42292 | 24.808 |
| `rust.wasm.nwasm` | ok | 10 | 12561.185 | 12526.149 | 12570.655 | 1.1317 | 12560.584 | 6890 | 2.469 |

### `safe_record_array`

10M by-value record updates in a Vec. Part 20 (`amd-avx512ifma-vaes-sha-adx`). Output: `493282795038660272`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 23729.513 | 23710.842 | 23780.068 | 1.0816 | 23728.359 | 1562 | 0.617 |
| `nurl.native.dispatch-off` | ok | 10 | 23724.429 | 23716.847 | 23744.090 | 1.0814 | 23720.491 | 1562 | 0.603 |
| `nurl.native.march-native` | ok | 10 | 21939.044 | 21908.099 | 21971.536 | 1.0000 | 21937.836 | 1540 | 0.607 |
| `c.native` | ok | 10 | 22717.912 | 22691.849 | 22734.971 | 1.0355 | 22716.552 | 1824 | 0.708 |
| `c.native.march-native` | ok | 10 | 22479.860 | 22470.219 | 22505.958 | 1.0247 | 22479.056 | 1894 | 0.677 |
| `rust.native` | ok | 10 | 27369.352 | 27348.394 | 27542.702 | 1.2475 | 27368.158 | 2278 | 0.837 |
| `rust.native.march-native` | ok | 10 | 28252.238 | 28215.990 | 28914.403 | 1.2878 | 28251.364 | 2256 | 0.844 |
| `nurl.wasm.wasmtime` | ok | 10 | 31210.910 | 31183.669 | 31354.594 | 1.4226 | 31241.520 | 44192 | 7.875 |
| `nurl.wasm.nwasm` | ok | 10 | 31698.127 | 31581.086 | 31809.474 | 1.4448 | 31696.984 | 4654 | 2.127 |
| `c.wasm.wasmtime` | ok | 10 | 28808.915 | 28669.849 | 28853.304 | 1.3131 | 28819.690 | 42278 | 4.600 |
| `c.wasm.nwasm` | ok | 10 | 30265.403 | 29914.030 | 30556.806 | 1.3795 | 30263.908 | 6560 | 1.661 |
| `rust.wasm.wasmtime` | ok | 10 | 28379.374 | 28236.751 | 28567.405 | 1.2936 | 28433.098 | 41802 | 27.061 |
| `rust.wasm.nwasm` | ok | 10 | 30201.644 | 29978.695 | 30318.887 | 1.3766 | 30198.455 | 7068 | 3.067 |

### `payload_state_machine`

10M events through an enum/result state machine. Part 16 (`amd-avx512ifma-vaes-sha-adx`). Output: `5347458162351205441`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 31510.499 | 31473.874 | 32511.278 | 1.0395 | 31508.206 | 1392 | 0.615 |
| `nurl.native.dispatch-off` | ok | 10 | 31523.430 | 31462.328 | 31594.050 | 1.0399 | 31521.058 | 1410 | 0.620 |
| `nurl.native.march-native` | ok | 10 | 31006.980 | 30964.439 | 31246.185 | 1.0229 | 31004.254 | 1426 | 0.614 |
| `c.native` | ok | 10 | 30547.561 | 30530.023 | 30595.656 | 1.0077 | 30545.221 | 1818 | 0.650 |
| `c.native.march-native` | ok | 10 | 30313.241 | 30273.698 | 30361.413 | 1.0000 | 30310.971 | 1742 | 0.655 |
| `rust.native` | ok | 10 | 30664.119 | 30595.572 | 30723.655 | 1.0116 | 30661.989 | 2184 | 0.831 |
| `rust.native.march-native` | ok | 10 | 30665.179 | 30641.629 | 30764.462 | 1.0116 | 30662.912 | 2226 | 0.864 |
| `nurl.wasm.wasmtime` | ok | 10 | 77944.573 | 77515.400 | 85574.729 | 2.5713 | 77967.228 | 42480 | 8.466 |
| `nurl.wasm.nwasm` | ok | 10 | 76908.828 | 76454.168 | 78086.235 | 2.5371 | 76902.705 | 4662 | 2.125 |
| `c.wasm.wasmtime` | ok | 10 | 44425.571 | 44386.571 | 44461.614 | 1.4656 | 44437.211 | 42684 | 4.837 |
| `c.wasm.nwasm` | ok | 10 | 43598.328 | 43356.822 | 43657.187 | 1.4383 | 43594.604 | 6404 | 1.637 |
| `rust.wasm.wasmtime` | ok | 10 | 44248.067 | 44180.091 | 44363.444 | 1.4597 | 44306.578 | 40536 | 25.942 |
| `rust.wasm.nwasm` | ok | 10 | 44876.041 | 44828.215 | 45235.620 | 1.4804 | 44872.752 | 6844 | 3.058 |

### `captured_closure_queue`

10M calls through a queue of 16 closures. Part 3 (`amd-avx512ifma-vaes-sha-adx`). Output: `7807778943232562778`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 36712.702 | 36373.663 | 38218.714 | 1.0082 | 36711.088 | 1396 | 0.619 |
| `nurl.native.dispatch-off` | ok | 10 | 36845.912 | 36161.466 | 37546.339 | 1.0118 | 36845.217 | 1436 | 0.561 |
| `nurl.native.march-native` | ok | 10 | 36414.479 | 36027.732 | 37712.725 | 1.0000 | 36413.466 | 1396 | 0.563 |
| `c.native` | ok | 10 | 37222.914 | 36814.872 | 39356.084 | 1.0222 | 37221.467 | 1696 | 0.591 |
| `c.native.march-native` | ok | 10 | 37234.492 | 36989.685 | 38974.880 | 1.0225 | 37233.740 | 1804 | 0.619 |
| `rust.native` | ok | 10 | 40255.003 | 39872.769 | 41673.021 | 1.1055 | 40253.909 | 2214 | 0.790 |
| `rust.native.march-native` | ok | 10 | 39416.861 | 39160.296 | 41394.632 | 1.0825 | 39415.072 | 2174 | 0.817 |
| `nurl.wasm.wasmtime` | ok | 10 | 53223.046 | 52402.426 | 56123.416 | 1.4616 | 53251.933 | 44664 | 7.387 |
| `nurl.wasm.nwasm` | ok | 10 | 60629.938 | 59617.390 | 63735.305 | 1.6650 | 60628.821 | 4806 | 1.904 |
| `c.wasm.wasmtime` | ok | 10 | 57054.426 | 56775.959 | 60054.677 | 1.5668 | 57067.494 | 42682 | 4.599 |
| `c.wasm.nwasm` | ok | 10 | 57998.162 | 56868.395 | 58602.239 | 1.5927 | 57996.485 | 6356 | 1.477 |
| `rust.wasm.wasmtime` | ok | 10 | 57075.185 | 56347.352 | 58270.635 | 1.5674 | 57113.554 | 40978 | 19.558 |
| `rust.wasm.nwasm` | ok | 10 | 62014.071 | 61457.266 | 65316.129 | 1.7030 | 62012.594 | 6772 | 2.690 |

### `dynamic_method_mix`

10M two-method calls on 64 trait objects. Part 7 (`amd-avx512ifma-vaes-sha-adx`). Output: `842230619483537169`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 49632.293 | 49238.179 | 50520.587 | 1.0299 | 49627.721 | 1392 | 0.648 |
| `nurl.native.dispatch-off` | ok | 10 | 49439.207 | 49237.172 | 50175.869 | 1.0259 | 49433.964 | 1392 | 0.612 |
| `nurl.native.march-native` | ok | 10 | 61865.287 | 61424.759 | 62298.378 | 1.2838 | 61861.018 | 1392 | 0.624 |
| `c.native` | ok | 10 | 53562.040 | 52928.440 | 54580.797 | 1.1115 | 53557.102 | 1704 | 0.650 |
| `c.native.march-native` | ok | 10 | 48190.183 | 48138.790 | 48511.671 | 1.0000 | 48185.348 | 1816 | 0.671 |
| `rust.native` | ok | 10 | 60385.457 | 60039.908 | 60648.865 | 1.2531 | 60379.984 | 2202 | 0.856 |
| `rust.native.march-native` | ok | 10 | 60599.478 | 60448.680 | 60997.463 | 1.2575 | 60594.805 | 2208 | 0.935 |
| `nurl.wasm.wasmtime` | ok | 10 | 86386.619 | 85571.264 | 99152.029 | 1.7926 | 86425.523 | 45702 | 7.681 |
| `nurl.wasm.nwasm` | ok | 10 | 95563.688 | 93074.591 | 96790.021 | 1.9831 | 95555.264 | 4786 | 2.391 |
| `c.wasm.wasmtime` | ok | 10 | 79448.908 | 79117.205 | 80823.572 | 1.6487 | 79460.624 | 43530 | 4.818 |
| `c.wasm.nwasm` | ok | 10 | 97187.495 | 96778.272 | 97912.600 | 2.0167 | 97179.789 | 6410 | 1.670 |
| `rust.wasm.wasmtime` | ok | 10 | 81786.377 | 81254.697 | 87832.173 | 1.6972 | 81840.443 | 41898 | 27.213 |
| `rust.wasm.nwasm` | ok | 10 | 103189.067 | 99311.711 | 104673.532 | 2.1413 | 103177.176 | 6948 | 3.110 |

### `csv_table_pipeline`

4 parses + scans of a 100k-row RFC 4180 table. Part 6 (`intel-avx512ifma-vaes-sha-adx`). Output: `1111406597239007603`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 32686.223 | 32568.731 | 32838.714 | 1.0000 | 32684.100 | 21056 | 0.664 |
| `nurl.native.dispatch-off` | ok | 10 | 32717.761 | 32608.474 | 32900.494 | 1.0010 | 32715.844 | 21056 | 0.654 |
| `nurl.native.march-native` | ok | 10 | 32937.932 | 32749.688 | 33089.009 | 1.0077 | 32935.919 | 21056 | 0.667 |
| `c.native` | ok | 10 | 47766.998 | 47093.424 | 48008.589 | 1.4614 | 47763.413 | 24822 | 0.622 |
| `c.native.march-native` | ok | 10 | 46397.235 | 45745.840 | 47540.164 | 1.4195 | 46394.474 | 24914 | 0.710 |
| `rust.native` | ok | 10 | 35241.258 | 35192.737 | 35511.278 | 1.0782 | 35238.640 | 26482 | 0.860 |
| `rust.native.march-native` | ok | 10 | 35335.029 | 35189.617 | 35398.236 | 1.0810 | 35332.648 | 26462 | 0.866 |
| `nurl.wasm.wasmtime` | ok | 10 | 72832.073 | 72687.719 | 72924.803 | 2.2282 | 72899.636 | 66802 | 9.227 |
| `nurl.wasm.nwasm` | ok | 10 | 68407.405 | 68274.499 | 69631.295 | 2.0929 | 68400.326 | 25864 | 2.364 |
| `c.wasm.wasmtime` | ok | 10 | 58308.820 | 58129.277 | 58424.144 | 1.7839 | 58336.484 | 80752 | 5.425 |
| `c.wasm.nwasm` | ok | 10 | 54815.582 | 54768.702 | 54972.171 | 1.6770 | 54807.882 | 43120 | 1.675 |
| `rust.wasm.wasmtime` | ok | 10 | 55400.133 | 55265.633 | 55583.484 | 1.6949 | 55481.617 | 78466 | 31.729 |
| `rust.wasm.nwasm` | ok | 10 | 53876.397 | 53766.005 | 54260.600 | 1.6483 | 53872.557 | 42164 | 3.249 |

### `chacha20`

ChaCha20 over 16 MiB (RFC 8439). Part 4 (`intel-avx512ifma-vaes-sha-adx`). Output: `335126746446435994`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 1204.049 | 1202.944 | 1317.326 | 1.0000 | 1203.808 | 1576 | 0.595 |
| `nurl.native.dispatch-off` | ok | 10 | 5644.056 | 5636.141 | 6073.320 | 4.6876 | 5643.712 | 1576 | 0.637 |
| `nurl.native.march-native` | ok | 10 | 1367.473 | 1366.037 | 1579.677 | 1.1357 | 1367.258 | 1568 | 0.606 |
| `c.native` | ok | 10 | 12196.243 | 12042.034 | 12686.503 | 10.1294 | 12195.686 | 1838 | 0.550 |
| `c.native.march-native` | ok | 10 | 11469.761 | 11158.372 | 11629.290 | 9.5260 | 11469.223 | 1930 | 0.723 |
| `rust.native` | ok | 10 | 12360.386 | 12287.348 | 12726.766 | 10.2657 | 12359.686 | 2168 | 0.779 |
| `rust.native.march-native` | ok | 10 | 13316.511 | 12979.905 | 13501.213 | 11.0598 | 13315.811 | 2208 | 0.827 |
| `nurl.wasm.wasmtime` | ok | 10 | 11473.078 | 11399.698 | 11801.785 | 9.5287 | 11509.019 | 43264 | 6.888 |
| `nurl.wasm.nwasm` | ok | 10 | 11026.469 | 10992.530 | 11516.198 | 9.1578 | 11025.910 | 4874 | 2.041 |
| `c.wasm.wasmtime` | ok | 10 | 14728.024 | 14400.271 | 14893.920 | 12.2321 | 14739.822 | 40684 | 4.558 |
| `c.wasm.nwasm` | ok | 10 | 15465.527 | 15209.120 | 15832.138 | 12.8446 | 15464.600 | 6376 | 1.374 |
| `rust.wasm.wasmtime` | ok | 10 | 14565.462 | 14256.236 | 15106.729 | 12.0971 | 14618.758 | 43448 | 24.190 |
| `rust.wasm.nwasm` | ok | 10 | 14696.610 | 14650.251 | 15409.082 | 12.2060 | 14695.703 | 6986 | 2.842 |

### `poly1305`

Poly1305 MACs over 64 MiB (RFC 8439). Part 17 (`intel-avx512ifma-vaes-sha-adx`). Output: `617985324282525503`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 3415.533 | 3407.881 | 3440.364 | 1.0058 | 3415.188 | 1440 | 0.703 |
| `nurl.native.dispatch-off` | ok | 10 | 9008.726 | 8977.294 | 9065.649 | 2.6530 | 9008.186 | 1416 | 0.702 |
| `nurl.native.march-native` | ok | 10 | 3395.680 | 3379.652 | 3412.202 | 1.0000 | 3395.303 | 1440 | 0.693 |
| `c.native` | ok | 10 | 9383.867 | 9365.516 | 9429.446 | 2.7635 | 9383.221 | 1838 | 0.590 |
| `c.native.march-native` | ok | 10 | 8650.165 | 8634.493 | 8665.461 | 2.5474 | 8649.622 | 1832 | 0.723 |
| `rust.native` | ok | 10 | 9376.393 | 9347.299 | 9396.929 | 2.7613 | 9375.818 | 2154 | 0.794 |
| `rust.native.march-native` | ok | 10 | 8668.501 | 8651.749 | 8690.585 | 2.5528 | 8667.897 | 2176 | 0.878 |
| `nurl.wasm.wasmtime` | ok | 10 | 33175.146 | 32832.534 | 33367.535 | 9.7698 | 33204.606 | 45236 | 7.416 |
| `nurl.wasm.nwasm` | ok | 10 | 26859.941 | 26799.344 | 26965.078 | 7.9100 | 26857.746 | 4758 | 1.805 |
| `c.wasm.wasmtime` | ok | 10 | 31697.243 | 31651.220 | 31835.275 | 9.3346 | 31709.592 | 40430 | 4.426 |
| `c.wasm.nwasm` | ok | 10 | 22313.191 | 22243.398 | 22405.909 | 6.5711 | 22312.171 | 6422 | 1.452 |
| `rust.wasm.wasmtime` | ok | 10 | 37541.832 | 37191.832 | 37631.036 | 11.0558 | 37593.007 | 42022 | 24.426 |
| `rust.wasm.nwasm` | ok | 10 | 22984.541 | 22946.380 | 23059.973 | 6.7688 | 22982.988 | 6964 | 2.434 |

### `blake2b`

BLAKE2b-512 over 32 MiB (RFC 7693). Part 1 (`amd-avx512ifma-vaes-sha-adx`). Output: `8708907482688270081`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 11994.251 | 11898.717 | 12150.689 | 1.0212 | 11993.332 | 1392 | 0.700 |
| `nurl.native.dispatch-off` | ok | 10 | 11992.283 | 11583.619 | 12281.229 | 1.0210 | 11989.172 | 1392 | 0.688 |
| `nurl.native.march-native` | ok | 10 | 11745.586 | 11699.963 | 11823.195 | 1.0000 | 11744.489 | 1392 | 0.703 |
| `c.native` | ok | 10 | 21427.428 | 21193.152 | 21722.075 | 1.8243 | 21425.781 | 1888 | 0.650 |
| `c.native.march-native` | ok | 10 | 20417.639 | 20287.480 | 22270.602 | 1.7383 | 20416.377 | 1932 | 0.677 |
| `rust.native` | ok | 10 | 23841.647 | 23701.330 | 23924.618 | 2.0298 | 23839.677 | 2240 | 0.885 |
| `rust.native.march-native` | ok | 10 | 22263.658 | 21691.717 | 22425.014 | 1.8955 | 22261.982 | 2180 | 0.944 |
| `nurl.wasm.wasmtime` | ok | 10 | 13991.408 | 13384.851 | 14099.742 | 1.1912 | 14024.693 | 45706 | 8.918 |
| `nurl.wasm.nwasm` | ok | 10 | 14896.017 | 14801.462 | 15039.444 | 1.2682 | 14894.570 | 4880 | 2.266 |
| `c.wasm.wasmtime` | ok | 10 | 23198.702 | 22967.296 | 23591.687 | 1.9751 | 23210.618 | 40282 | 4.882 |
| `c.wasm.nwasm` | ok | 10 | 23787.610 | 23724.382 | 23997.597 | 2.0252 | 23784.646 | 6428 | 1.599 |
| `rust.wasm.wasmtime` | ok | 10 | 30094.262 | 29284.509 | 30893.058 | 2.5622 | 30140.800 | 40126 | 21.903 |
| `rust.wasm.nwasm` | ok | 10 | 27511.566 | 26667.540 | 27737.656 | 2.3423 | 27508.863 | 6522 | 3.108 |

### `sha512`

SHA-512 over 16 MiB (FIPS 180-4). Part 21 (`amd-avx512ifma-vaes-sha-adx`). Output: `3358080520504852300`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 14139.182 | 13989.096 | 14484.930 | 1.1023 | 14138.487 | 1502 | 0.649 |
| `nurl.native.dispatch-off` | ok | 10 | 14159.983 | 13986.775 | 14614.649 | 1.1039 | 14159.320 | 1504 | 0.625 |
| `nurl.native.march-native` | ok | 10 | 13354.668 | 12979.115 | 13909.118 | 1.0411 | 13354.087 | 1440 | 0.600 |
| `c.native` | ok | 10 | 16549.256 | 16197.131 | 16802.266 | 1.2902 | 16548.544 | 1896 | 0.617 |
| `c.native.march-native` | ok | 10 | 13664.456 | 13188.208 | 14143.729 | 1.0653 | 13663.414 | 1932 | 0.643 |
| `rust.native` | ok | 10 | 15839.246 | 15358.706 | 16376.915 | 1.2348 | 15838.129 | 2164 | 0.819 |
| `rust.native.march-native` | ok | 10 | 12827.267 | 12538.188 | 13021.776 | 1.0000 | 12826.335 | 2166 | 0.931 |
| `nurl.wasm.wasmtime` | ok | 10 | 17174.653 | 16992.581 | 17601.895 | 1.3389 | 17205.604 | 45250 | 6.970 |
| `nurl.wasm.nwasm` | ok | 10 | 17626.464 | 17416.929 | 18213.292 | 1.3741 | 17625.317 | 4778 | 2.164 |
| `c.wasm.wasmtime` | ok | 10 | 18438.139 | 17827.022 | 19146.618 | 1.4374 | 18449.226 | 42714 | 4.407 |
| `c.wasm.nwasm` | ok | 10 | 20088.023 | 19596.182 | 20660.731 | 1.5660 | 20087.022 | 6358 | 1.518 |
| `rust.wasm.wasmtime` | ok | 10 | 18352.098 | 17987.776 | 18557.142 | 1.4307 | 18394.475 | 43090 | 20.782 |
| `rust.wasm.nwasm` | ok | 10 | 19877.790 | 19430.575 | 20607.056 | 1.5497 | 19876.852 | 6562 | 2.756 |

### `x25519`

1000 chained X25519 scalar mults (RFC 7748). Part 24 (`amd-avx512ifma-vaes-sha-adx`). Output: `4027493261639291887`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 10 | 13833.021 | 13286.615 | 14566.113 | 1.0000 | 13831.623 | 1448 | 0.681 |
| `nurl.native.dispatch-off` | ok | 10 | 17274.194 | 16955.993 | 17973.136 | 1.2488 | 17272.796 | 1392 | 0.632 |
| `nurl.native.march-native` | ok | 10 | 14134.692 | 13527.846 | 15072.348 | 1.0218 | 14133.767 | 1448 | 0.648 |
| `c.native` | ok | 10 | 24151.462 | 23257.503 | 26801.615 | 1.7459 | 24150.132 | 1730 | 0.706 |
| `c.native.march-native` | ok | 10 | 22482.867 | 21909.020 | 24425.871 | 1.6253 | 22481.205 | 1720 | 0.781 |
| `rust.native` | ok | 10 | 22860.453 | 22293.752 | 24476.031 | 1.6526 | 22859.269 | 2186 | 0.864 |
| `rust.native.march-native` | ok | 10 | 23525.649 | 22638.370 | 27092.915 | 1.7007 | 23523.743 | 2170 | 0.963 |
| `nurl.wasm.wasmtime` | ok | 10 | 112646.680 | 104489.486 | 121072.612 | 8.1433 | 112694.874 | 45270 | 9.290 |
| `nurl.wasm.nwasm` | ok | 10 | 62650.273 | 59970.761 | 66178.740 | 4.5290 | 62645.086 | 5266 | 2.430 |
| `c.wasm.wasmtime` | ok | 10 | 139307.230 | 134117.871 | 149473.590 | 10.0706 | 139329.462 | 51944 | 4.916 |
| `c.wasm.nwasm` | ok | 10 | 61517.197 | 59940.710 | 64441.127 | 4.4471 | 61512.703 | 14574 | 1.716 |
| `rust.wasm.wasmtime` | ok | 10 | 180899.774 | 173710.074 | 187701.423 | 13.0774 | 180969.246 | 51660 | 27.705 |
| `rust.wasm.nwasm` | ok | 10 | 61260.769 | 59945.601 | 66303.455 | 4.4286 | 61257.266 | 16864 | 3.279 |

## Compile time

Median wall ms of the whole build of each artefact (NURL native: `nurlc` + clang).

| Benchmark | `nurl.native` | `nurl.native.march-native` | `nurl.wasm` | `c.native` | `c.native.march-native` | `c.wasm` | `rust.native` | `rust.native.march-native` | `rust.wasm` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| _(floor)_ | _67.567_ | _81.968_ | _52.575_ | _26.726_ | _25.871_ | _33.619_ | _57.428_ | _58.823_ | _71.399_ |
| `lcg` | 80.034 | 81.348 | 56.173 | 31.695 | 32.128 | 33.100 | 65.844 | 69.015 | 78.093 |
| `packet_classifier` | 62.338 | 63.680 | 43.317 | 24.956 | 24.248 | 24.632 | 51.046 | 49.828 | 58.600 |
| `ring_write` | 68.842 | 67.609 | 53.236 | 26.298 | 24.748 | 23.086 | 53.430 | 54.194 | 64.560 |
| `histogram_bins` | 79.251 | 86.165 | 69.984 | 34.324 | 35.828 | 35.004 | 67.246 | 71.062 | 77.898 |
| `prefix_scan` | 78.657 | 80.043 | 64.575 | 35.694 | 36.530 | 33.955 | 68.239 | 68.370 | 73.269 |
| `binary_search` | 95.338 | 96.195 | 83.365 | 37.049 | 39.011 | 40.428 | 75.993 | 81.348 | 90.672 |
| `sort_window` | 104.244 | 103.718 | 95.364 | 42.583 | 44.900 | 43.459 | 87.642 | 87.605 | 97.633 |
| `bloom_filter` | 86.267 | 89.516 | 77.307 | 37.697 | 43.895 | 37.796 | 69.905 | 74.182 | 81.573 |
| `hash_join` | 164.322 | 169.196 | 149.302 | 64.498 | 75.056 | 39.695 | 110.179 | 122.608 | 123.799 |
| `sieve` | 80.810 | 86.412 | 59.823 | 33.977 | 35.743 | 29.353 | 72.745 | 90.362 | 81.272 |
| `fib` | 80.691 | 79.279 | 63.710 | 35.900 | 36.775 | 38.718 | 71.666 | 72.558 | 80.536 |
| `collatz` | 80.381 | 81.687 | 59.300 | 32.998 | 31.862 | 32.141 | 68.640 | 70.451 | 81.470 |
| `matmul` | 106.479 | 112.398 | 90.868 | 46.165 | 55.984 | 42.286 | 95.782 | 104.883 | 106.269 |
| `json_parse` | 377.643 | 383.679 | 347.314 | 68.250 | 71.344 | 40.916 | 176.729 | 183.591 | 159.038 |
| `nbody` | 77.490 | 81.185 | 69.081 | 39.517 | 38.160 | 25.564 | 70.093 | 71.319 | 78.325 |
| `safe_record_array` | 213.052 | 198.797 | 103.320 | 38.545 | 43.688 | 36.346 | 83.821 | 87.731 | 92.199 |
| `payload_state_machine` | 176.331 | 181.823 | 123.391 | 42.717 | 44.664 | 46.020 | 91.229 | 94.222 | 198.860 |
| `captured_closure_queue` | 188.054 | 191.715 | 101.513 | 38.753 | 41.169 | 29.516 | 95.086 | 98.387 | 91.290 |
| `dynamic_method_mix` | 222.902 | 225.121 | 132.807 | 44.632 | 47.951 | 35.615 | 105.274 | 107.537 | 107.047 |
| `csv_table_pipeline` | 651.275 | 667.586 | 503.017 | 146.214 | 155.458 | 34.934 | 259.003 | 268.990 | 262.968 |
| `chacha20` | 405.662 | 341.790 | 564.420 | 41.701 | 40.216 | 25.312 | 83.297 | 81.635 | 85.179 |
| `poly1305` | 313.231 | 291.950 | 287.318 | 51.708 | 50.798 | 25.999 | 98.206 | 99.018 | 106.250 |
| `blake2b` | 292.182 | 290.905 | 191.038 | 54.108 | 61.776 | 35.691 | 113.002 | 122.192 | 116.437 |
| `sha512` | 255.849 | 269.447 | 157.673 | 43.695 | 52.108 | 30.007 | 92.484 | 94.585 | 89.085 |
| `x25519` | 1081.752 | 989.309 | 727.608 | 485.781 | 456.411 | 37.409 | 563.479 | 551.171 | 571.978 |

## Artefact size

Bytes as built, and after removing debug information: native with `strip`, wasm with
every custom section removed. The `.debug_*` sections and custom sections present are
in the JSON (`facts`).

| Benchmark | `nurl.native` | `nurl.native.march-native` | `nurl.wasm` | `c.native` | `c.native.march-native` | `c.wasm` | `rust.native` | `rust.native.march-native` | `rust.wasm` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `lcg` | 11888 / 8336 | 12080 / 8528 | 25919 / 25919 | 6176 / 4520 | 6256 / 4600 | 951976 / 20755 | 4493016 / 337472 | 4493096 / 337552 | 2188619 / 52499 |
| `packet_classifier` | 11888 / 8336 | 12016 / 8464 | 25876 / 25876 | 6176 / 4504 | 6336 / 4664 | 952047 / 20713 | 4493416 / 337608 | 4493576 / 337768 | 2188562 / 52259 |
| `ring_write` | 12216 / 8576 | 12536 / 8896 | 26141 / 26141 | 6368 / 4672 | 6408 / 4744 | 952321 / 20785 | 4493432 / 337672 | 4493592 / 337832 | 2188603 / 52342 |
| `histogram_bins` | 12536 / 8896 | 13240 / 9600 | 26238 / 26238 | 6608 / 4912 | 7216 / 5544 | 952522 / 20868 | 4493680 / 337896 | 4494400 / 338616 | 2188707 / 52422 |
| `prefix_scan` | 12144 / 8592 | 12080 / 8528 | 26328 / 26328 | 6424 / 4760 | 6424 / 4760 | 953298 / 21148 | 4493648 / 337880 | 4493648 / 337880 | 2188963 / 52696 |
| `binary_search` | 13128 / 9512 | 13256 / 9640 | 26250 / 26250 | 6760 / 5096 | 6856 / 5192 | 953053 / 21293 | 4494360 / 338576 | 4494520 / 338736 | 2189499 / 53162 |
| `sort_window` | 12368 / 8784 | 12368 / 8784 | 26517 / 26517 | 6408 / 4744 | 6488 / 4824 | 953593 / 21243 | 4493744 / 337976 | 4493744 / 337976 | 2189058 / 52791 |
| `bloom_filter` | 12408 / 8768 | 12920 / 9280 | 26381 / 26381 | 6512 / 4816 | 7216 / 5520 | 953585 / 21009 | 4493608 / 337832 | 4493800 / 338024 | 2188821 / 52548 |
| `hash_join` | 19760 / 16088 | 17008 / 13336 | 28421 / 28421 | 8480 / 6784 | 9696 / 8000 | 960652 / 23026 | 4495856 / 340104 | 4497104 / 341352 | 2191138 / 54830 |
| `sieve` | 12536 / 8896 | 13112 / 9472 | 26219 / 26219 | 7016 / 5264 | 7416 / 5664 | 953223 / 21485 | 4492992 / 337576 | 4493568 / 338152 | 2188591 / 52424 |
| `fib` | 11864 / 8272 | 11864 / 8272 | 25875 / 25875 | 6272 / 4584 | 6272 / 4584 | 952012 / 20711 | 4492560 / 337144 | 4492560 / 337144 | 2188197 / 52114 |
| `collatz` | 11824 / 8272 | 12016 / 8464 | 25860 / 25860 | 6136 / 4472 | 6296 / 4632 | 952064 / 20698 | 4492448 / 337064 | 4492608 / 337224 | 2188175 / 52101 |
| `matmul` | 12856 / 9216 | 14584 / 10944 | 26486 / 26486 | 7112 / 5360 | 8968 / 7216 | 953856 / 21729 | 4493840 / 338240 | 4495216 / 339616 | 2189317 / 53079 |
| `json_parse` | 43368 / 35584 | 43432 / 35648 | 49004 / 49004 | 10040 / 7968 | 10056 / 7984 | 1045292 / 29914 | 4507144 / 348856 | 4507144 / 348856 | 2219734 / 77384 |
| `nbody` | 13768 / 10152 | 13832 / 10216 | 28093 / 28093 | 8112 / 6264 | 7968 / 6120 | 956165 / 22677 | 4494312 / 338936 | 4494280 / 338904 | 2189868 / 53804 |
| `safe_record_array` | 34256 / 27616 | 34768 / 28128 | 37447 / 37447 | 6872 / 5144 | 8552 / 6824 | 955771 / 21938 | 4494568 / 338528 | 4494968 / 338928 | 2190015 / 53502 |
| `payload_state_machine` | 28152 / 22272 | 28216 / 22336 | 34420 / 34420 | 7048 / 5280 | 7048 / 5280 | 958029 / 21890 | 4495216 / 339112 | 4495200 / 339096 | 2190264 / 53672 |
| `captured_closure_queue` | 39920 / 32304 | 39920 / 32304 | 40244 / 40244 | 9120 / 7088 | 9248 / 7216 | 961994 / 23456 | 4500304 / 342104 | 4500528 / 342328 | 2193399 / 55504 |
| `dynamic_method_mix` | 38920 / 31416 | 38920 / 31416 | 39111 / 39111 | 8872 / 6608 | 8888 / 6624 | 959354 / 22634 | 4498352 / 340904 | 4498352 / 340904 | 2192089 / 54736 |
| `csv_table_pipeline` | 71784 / 63784 | 72040 / 64040 | 71096 / 71096 | 17232 / 15136 | 17792 / 15696 | 988574 / 30491 | 4505104 / 348512 | 4505808 / 349216 | 2199785 / 62681 |
| `chacha20` | 47392 / 41128 | 41408 / 34920 | 40348 / 40348 | 7648 / 5928 | 8016 / 6296 | 959651 / 22481 | 4494016 / 338584 | 4494448 / 339016 | 2189791 / 53609 |
| `poly1305` | 40520 / 33800 | 39184 / 32136 | 35872 / 35872 | 7520 / 5800 | 7552 / 5832 | 957699 / 22301 | 4493824 / 338392 | 4493680 / 338248 | 2189484 / 53291 |
| `blake2b` | 41048 / 34504 | 42008 / 35464 | 44266 / 44266 | 9072 / 7256 | 9824 / 8008 | 962177 / 23847 | 4496400 / 340904 | 4497488 / 341992 | 2191875 / 55593 |
| `sha512` | 38656 / 31904 | 38848 / 32096 | 42421 / 42421 | 8368 / 6584 | 9872 / 8088 | 958693 / 23155 | 4495056 / 339568 | 4496576 / 341088 | 2190816 / 54544 |
| `x25519` | 48640 / 42472 | 48592 / 42472 | 49600 / 49600 | 40312 / 38592 | 34352 / 32664 | 1203806 / 76839 | 4527024 / 371592 | 4521376 / 365944 | 2244464 / 108356 |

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
| `json_parse` | nurl | 155 | — | — |
| `json_parse` | c | 89 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `json_parse` | rust | 292 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `nbody` | nurl | 73 | — | — |
| `nbody` | c | 46 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `nbody` | rust | 217 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `safe_record_array` | nurl | 107 | — | — |
| `safe_record_array` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `safe_record_array` | rust | 221 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `payload_state_machine` | nurl | 99 | — | — |
| `payload_state_machine` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `payload_state_machine` | rust | 222 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `captured_closure_queue` | nurl | 124 | — | — |
| `captured_closure_queue` | c | 58 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `captured_closure_queue` | rust | 235 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `dynamic_method_mix` | nurl | 122 | — | — |
| `dynamic_method_mix` | c | 60 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `dynamic_method_mix` | rust | 232 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `csv_table_pipeline` | nurl | 142 | — | __m3_crt ×1 |
| `csv_table_pipeline` | c | 58 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `csv_table_pipeline` | rust | 229 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `chacha20` | nurl | 100 | — | — |
| `chacha20` | c | 49 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `chacha20` | rust | 219 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `poly1305` | nurl | 101 | — | __m3_crt ×1 |
| `poly1305` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | __m3_crt ×1 |
| `poly1305` | rust | 220 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | __m3_rust ×1 |
| `blake2b` | nurl | 103 | — | — |
| `blake2b` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `blake2b` | rust | 221 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `sha512` | nurl | 110 | — | — |
| `sha512` | c | 50 | `+bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +sign-ext` | — |
| `sha512` | rust | 221 | `+bulk-memory +bulk-memory-opt +call-indirect-overlong +extended-const +multivalue +mutable-globals +nontrapping-fptoint +reference-types +sign-ext` | — |
| `x25519` | nurl | 103 | — | __m3_crt ×1 |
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


# WebAssembly and native benchmark — raw measurements

Generated `2026-12-14T10:39:42Z` by `bench/wasmraw.py report`. Generated file; the next run
overwrites it. Every number below is in [`results/wasmraw.json`](results/wasmraw.json), with every individual
sample.

| Item | Value |
|---|---|
| Commit | `439ca4b48a2af7fa8c6b7be23353331d0c7083f2` |
| CI run | https://github.com/nurl-lang/nurl/actions/runs/49266099833 |
| Workload scale | ×1 (`BENCH_SCALE` in every source) |
| Timed runs per cell | 5 |
| Timed compiles per artefact | 3 |
| Per-run timeout | 1800 s |
| Run-order seed | 2021459577 |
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
| `nurl.native` | `nurlc <src.nu>` → `.ll`; `clang -O2 -flto -Wl,--as-needed <.ll> stdlib/runtime.o -lm -lpthread` (+ the FFI libs the runtime was built against) | `<nurl native>` |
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
| 0 | `binary_search` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 1 | `blake2b` | Intel(R) Xeon(R) Platinum 8370C CPU @ 2.80GHz | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365620 | `Linux 7.0.0-1020-azure x86_64` | schedutil |
| 2 | `bloom_filter` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366636 | `Linux 7.0.0-1020-azure x86_64` | — |
| 3 | `captured_closure_queue` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077524 | `Linux 7.0.0-1018-aws x86_64` | — |
| 4 | `chacha20` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366636 | `Linux 7.0.0-1020-azure x86_64` | — |
| 5 | `collatz` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 6 | `csv_table_pipeline` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 7 | `dynamic_method_mix` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 8 | `fib` | AMD EPYC 7763 64-Core Processor | `amd-avx2-vaes-sha-adx` | 4 | 16366628 | `Linux 7.0.0-1020-azure x86_64` | — |
| 9 | `hash_join` | Intel(R) Xeon(R) Platinum 8370C CPU @ 2.80GHz | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365616 | `Linux 7.0.0-1020-azure x86_64` | schedutil |
| 10 | `histogram_bins` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077512 | `Linux 7.0.0-1018-aws x86_64` | — |
| 11 | `json_parse` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077528 | `Linux 7.0.0-1018-aws x86_64` | — |
| 12 | `lcg` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077528 | `Linux 7.0.0-1018-aws x86_64` | — |
| 13 | `matmul` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 14 | `nbody` | INTEL(R) XEON(R) PLATINUM 8573C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365616 | `Linux 7.0.0-1020-azure x86_64` | schedutil |
| 15 | `packet_classifier` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077520 | `Linux 7.0.0-1018-aws x86_64` | — |
| 16 | `payload_state_machine` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 17 | `poly1305` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366624 | `Linux 7.0.0-1020-azure x86_64` | — |
| 18 | `prefix_scan` | AMD EPYC 9V45 96-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 19 | `ring_write` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077516 | `Linux 7.0.0-1018-aws x86_64` | — |
| 20 | `safe_record_array` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 21 | `sha512` | Intel(R) Xeon(R) 6973P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16365612 | `Linux 7.0.0-1020-azure x86_64` | schedutil |
| 22 | `sieve` | Intel(R) Xeon(R) 6975P-C | `intel-avx512ifma-vaes-sha-adx` | 4 | 16077520 | `Linux 7.0.0-1018-aws x86_64` | — |
| 23 | `sort_window` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366632 | `Linux 7.0.0-1020-azure x86_64` | — |
| 24 | `x25519` | AMD EPYC 9V74 80-Core Processor | `amd-avx512ifma-vaes-sha-adx` | 4 | 16366628 | `Linux 7.0.0-1020-azure x86_64` | — |

CPU flags per part (the dispatch-relevant set `bench/cpu_env.py` reads):

* part 0: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 1: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 2: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 3: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 4: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 5: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 6: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 7: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 8: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq`
* part 9: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 10: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 11: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 12: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 13: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 14: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 15: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 16: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 17: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 18: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 19: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 20: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 21: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 22: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 23: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`
* part 24: `aes pclmulqdq avx avx2 bmi2 adx sha_ni vaes vpclmulqdq gfni avx512f avx512vl avx512bw avx512ifma avx512vbmi`

## Toolchains

| Tool | Version |
|---|---|
| nurl | `v0.102.0-23-g439ca4b48` |
| clang | `clang version 23.1.5 (https://github.com/llvm/llvm-project 392dfff97d29b59d77e5cac6d4b6ef2585fe7117)` |
| rustc | `rustc 1.100.1 (20ddd0171 2026-11-25)` |
| zig | `zig 0.17.1` |
| wasmtime | `wasmtime 48.0.2 (e9f1ea232 2026-09-10)` |
| wasmbuilder | `wasmbuilder 0.3.9` |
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
| 0 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 1 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 2 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 3 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 4 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 5 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 6 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 7 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 8 | `avx2 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 9 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 10 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 11 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 12 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 13 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 14 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 15 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 16 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 17 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 18 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 19 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 20 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 21 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 22 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 23 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |
| 24 | `avx512 adx` | `v128 portable` | `v128-narrow portable` | `v128-narrow portable` |

The two words are `chacha20poly1305_cpu_tier` and `x25519_cpu_tier`
(`stdlib/std/chacha20poly1305.nu`, `stdlib/std/x25519.nu`).

## Native cells

Median wall-clock ms. Bold: lowest in the table's row.

| Benchmark | NURL | NURL dispatch-off | NURL -march | C | C -march | Rust | Rust -march |
|---|---:|---:|---:|---:|---:|---:|---:|
| _(floor, measured in the `lcg` job)_ | _0.576_ | _0.508_ | _0.531_ | _0.564_ | _0.554_ | _0.637_ | _0.672_ |
| `lcg` | 31.798 | 31.804 | **31.730** | 31.758 | 31.779 | 31.984 | 31.907 |
| `packet_classifier` | 51.890 | **51.885** | 56.708 | 55.526 | 56.542 | 55.625 | 57.092 |
| `ring_write` | 34.913 | 34.712 | 33.776 | 35.190 | 34.583 | 34.772 | **33.764** |
| `histogram_bins` | 32.889 | 32.795 | **32.363** | 33.003 | 32.407 | 32.971 | 32.543 |
| `prefix_scan` | 15.106 | **14.863** | 14.958 | 15.164 | 15.223 | 15.118 | 15.074 |
| `binary_search` | 31.529 | 31.634 | 26.248 | 25.672 | **21.402** | 31.318 | 25.406 |
| `sort_window` | 23.154 | 23.084 | 22.785 | 40.358 | 43.884 | 22.806 | **22.779** |
| `bloom_filter` | 13.430 | **12.784** | 13.885 | 15.328 | 13.646 | 15.534 | 12.915 |
| `hash_join` | **23.222** | 23.294 | 28.907 | 27.678 | 27.622 | 27.740 | 27.012 |
| `sieve` | 37.112 | 36.354 | 34.901 | 37.521 | **34.730** | 37.002 | 35.137 |
| `fib` | 27.124 | 27.154 | 27.862 | 27.276 | 27.270 | 24.554 | **24.509** |
| `collatz` | 10.499 | **9.994** | 10.178 | 10.094 | 10.393 | 10.162 | 10.352 |
| `matmul` | 19.524 | 19.080 | 17.206 | 19.382 | **17.168** | 19.227 | 17.287 |
| `json_parse` | 4.195 | **3.625** | 4.119 | 6.791 | 7.304 | 9.351 | 9.643 |
| `nbody` | 27.488 | 27.417 | 32.035 | 28.493 | 31.390 | **25.195** | 26.267 |
| `safe_record_array` | 47.953 | 47.874 | **45.374** | 46.286 | 45.889 | 55.888 | 57.541 |
| `payload_state_machine` | 62.634 | 61.677 | 63.471 | 63.324 | 61.872 | **61.502** | 61.934 |
| `captured_closure_queue` | 83.280 | 83.239 | 83.442 | 72.369 | **69.137** | 82.154 | 82.080 |
| `dynamic_method_mix` | 143.069 | 141.483 | 118.582 | 128.644 | 116.009 | 117.391 | **115.106** |
| `csv_table_pipeline` | 73.166 | 73.418 | 72.899 | 88.122 | 83.083 | **71.625** | 72.044 |
| `chacha20` | **3.913** | 11.568 | 3.957 | 31.789 | 26.047 | 34.711 | 28.250 |
| `poly1305` | 10.033 | 18.557 | **9.144** | 17.750 | 18.522 | 17.916 | 17.873 |
| `blake2b` | 42.824 | 43.062 | **41.480** | 59.053 | 56.492 | 65.242 | 55.314 |
| `sha512` | 30.876 | **30.722** | 31.250 | 34.172 | 35.080 | 37.563 | 33.706 |
| `x25519` | **27.352** | 34.857 | 28.160 | 47.305 | 45.714 | 45.251 | 46.054 |

## wasm cells

Median wall-clock ms. Bold: lowest in the table's row.

| Benchmark | NURL wasmtime | NURL nwasm | C wasmtime | C nwasm | Rust wasmtime | Rust nwasm |
|---|---:|---:|---:|---:|---:|---:|
| _(floor, measured in the `lcg` job)_ | _6.843_ | _1.832_ | _5.241_ | _1.234_ | _23.482_ | _2.446_ |
| `lcg` | 50.724 | **34.400** | 50.077 | 36.697 | 57.185 | 37.046 |
| `packet_classifier` | 60.858 | **41.772** | 57.527 | 44.530 | 65.805 | 44.921 |
| `ring_write` | 62.047 | **39.141** | 60.013 | 41.216 | 66.951 | 41.747 |
| `histogram_bins` | 59.833 | **35.189** | 58.250 | 39.142 | 64.371 | 38.103 |
| `prefix_scan` | 22.240 | **7.358** | 21.964 | 11.893 | 25.907 | 11.417 |
| `binary_search` | 75.763 | **46.494** | 76.716 | 49.773 | 80.454 | 54.012 |
| `sort_window` | 60.939 | 39.713 | 50.597 | 39.060 | 54.739 | **37.499** |
| `bloom_filter` | 38.032 | **16.737** | 41.169 | 25.195 | 42.695 | 19.643 |
| `hash_join` | 72.986 | **45.996** | 67.871 | 52.937 | 80.992 | 55.999 |
| `sieve` | 60.122 | **43.651** | 56.822 | 45.562 | 65.224 | 48.421 |
| `fib` | 78.648 | 41.513 | 71.814 | 44.547 | 88.920 | **39.658** |
| `collatz` | 39.023 | **19.506** | 36.192 | 23.105 | 43.003 | 23.090 |
| `matmul` | 35.125 | **20.996** | 33.521 | 24.670 | 39.119 | 24.345 |
| `json_parse` | 34.368 | 16.703 | 23.838 | **15.133** | 42.121 | 19.393 |
| `nbody` | 54.961 | 40.868 | 51.417 | 36.233 | 62.482 | **35.530** |
| `safe_record_array` | 95.973 | 71.022 | 81.095 | 69.974 | 85.873 | **68.561** |
| `payload_state_machine` | 151.744 | 130.843 | 109.337 | **93.041** | 111.479 | 99.746 |
| `captured_closure_queue` | 161.599 | 147.596 | 148.293 | **135.041** | 161.759 | 145.154 |
| `dynamic_method_mix` | 249.427 | 265.907 | **225.810** | 254.958 | 231.242 | 258.296 |
| `csv_table_pipeline` | 173.095 | 139.762 | 149.648 | 130.300 | 139.748 | **117.049** |
| `chacha20` | 69.550 | **45.522** | 63.399 | 47.377 | 67.720 | 48.285 |
| `poly1305` | 120.143 | 62.494 | 116.821 | **60.883** | 140.509 | 61.423 |
| `blake2b` | 98.152 | **60.539** | 98.776 | 82.446 | 126.979 | 105.788 |
| `sha512` | 61.417 | **47.505** | 66.404 | 55.343 | 64.855 | 48.522 |
| `x25519` | 251.918 | **135.143** | 337.727 | 150.310 | 420.614 | 153.811 |

## Wins

Per comparison: how many rows each cell won (lowest median wall time). A tie counts
for every tied cell. Rows where a cell of the comparison is not ok are counted only
among the cells that are.

**native, default flags: NURL / C / Rust** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native` | 11 |
| `rust.native` | 9 |
| `c.native` | 5 |

**native, -march=native: NURL / C / Rust** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native.march-native` | 11 |
| `rust.native.march-native` | 8 |
| `c.native.march-native` | 6 |

**native, NURL CPU dispatch off vs C / Rust default flags** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.native.dispatch-off` | 14 |
| `rust.native` | 6 |
| `c.native` | 5 |

**wasm on wasmtime: NURL / C / Rust module** (25 rows)

| Cell | Rows won |
|---|---:|
| `c.wasm.wasmtime` | 19 |
| `nurl.wasm.wasmtime` | 5 |
| `rust.wasm.wasmtime` | 1 |

**wasm on nwasm: NURL / C / Rust module** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.nwasm` | 15 |
| `c.wasm.nwasm` | 5 |
| `rust.wasm.nwasm` | 5 |

**NURL module: wasmtime / nwasm** (25 rows)

| Cell | Rows won |
|---|---:|
| `nurl.wasm.nwasm` | 24 |
| `nurl.wasm.wasmtime` | 1 |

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
| `nurl.native.march-native` | 5 |
| `nurl.native.dispatch-off` | 4 |
| `c.native.march-native` | 4 |
| `rust.native.march-native` | 4 |
| `nurl.native` | 3 |
| `rust.native` | 3 |
| `nurl.wasm.nwasm` | 2 |
| `c.native` | 0 |
| `nurl.wasm.wasmtime` | 0 |
| `c.wasm.wasmtime` | 0 |
| `c.wasm.nwasm` | 0 |
| `rust.wasm.wasmtime` | 0 |
| `rust.wasm.nwasm` | 0 |

### Winner per row

`next / winner` is the next-lowest median in the comparison divided by the winner's.

| Benchmark | Comparison | Winner | Median ms | next / winner |
|---|---|---|---:|---:|
| `lcg` | native, default flags: NURL / C / Rust | `c.native` | 31.758 | 1.0012 |
| `lcg` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 31.730 | 1.0015 |
| `lcg` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 31.758 | 1.0015 |
| `lcg` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 50.077 | 1.0129 |
| `lcg` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 34.400 | 1.0668 |
| `lcg` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 34.400 | 1.4745 |
| `lcg` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 36.697 | 1.3646 |
| `lcg` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 37.046 | 1.5436 |
| `lcg` | all thirteen cells | `nurl.native.march-native` | 31.730 | 1.0009 |
| `packet_classifier` | native, default flags: NURL / C / Rust | `nurl.native` | 51.890 | 1.0701 |
| `packet_classifier` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 56.542 | 1.0029 |
| `packet_classifier` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 51.885 | 1.0702 |
| `packet_classifier` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 57.527 | 1.0579 |
| `packet_classifier` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 41.772 | 1.0660 |
| `packet_classifier` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 41.772 | 1.4569 |
| `packet_classifier` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 44.530 | 1.2919 |
| `packet_classifier` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 44.921 | 1.4649 |
| `packet_classifier` | all thirteen cells | `nurl.wasm.nwasm` | 41.772 | 1.0660 |
| `ring_write` | native, default flags: NURL / C / Rust | `rust.native` | 34.772 | 1.0041 |
| `ring_write` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 33.764 | 1.0004 |
| `ring_write` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 34.712 | 1.0017 |
| `ring_write` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 60.013 | 1.0339 |
| `ring_write` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 39.141 | 1.0530 |
| `ring_write` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 39.141 | 1.5852 |
| `ring_write` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 41.216 | 1.4561 |
| `ring_write` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 41.747 | 1.6037 |
| `ring_write` | all thirteen cells | `rust.native.march-native` | 33.764 | 1.0004 |
| `histogram_bins` | native, default flags: NURL / C / Rust | `nurl.native` | 32.889 | 1.0025 |
| `histogram_bins` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 32.363 | 1.0014 |
| `histogram_bins` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 32.795 | 1.0054 |
| `histogram_bins` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 58.250 | 1.0272 |
| `histogram_bins` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 35.189 | 1.0828 |
| `histogram_bins` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 35.189 | 1.7003 |
| `histogram_bins` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 39.142 | 1.4882 |
| `histogram_bins` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 38.103 | 1.6894 |
| `histogram_bins` | all thirteen cells | `nurl.native.march-native` | 32.363 | 1.0014 |
| `prefix_scan` | native, default flags: NURL / C / Rust | `nurl.native` | 15.106 | 1.0008 |
| `prefix_scan` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 14.958 | 1.0078 |
| `prefix_scan` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 14.863 | 1.0172 |
| `prefix_scan` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 21.964 | 1.0126 |
| `prefix_scan` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 7.358 | 1.5517 |
| `prefix_scan` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 7.358 | 3.0228 |
| `prefix_scan` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 11.893 | 1.8468 |
| `prefix_scan` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 11.417 | 2.2692 |
| `prefix_scan` | all thirteen cells | `nurl.wasm.nwasm` | 7.358 | 1.5517 |
| `binary_search` | native, default flags: NURL / C / Rust | `c.native` | 25.672 | 1.2199 |
| `binary_search` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 21.402 | 1.1871 |
| `binary_search` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 25.672 | 1.2199 |
| `binary_search` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 75.763 | 1.0126 |
| `binary_search` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 46.494 | 1.0705 |
| `binary_search` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 46.494 | 1.6295 |
| `binary_search` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 49.773 | 1.5413 |
| `binary_search` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 54.012 | 1.4896 |
| `binary_search` | all thirteen cells | `c.native.march-native` | 21.402 | 1.1871 |
| `sort_window` | native, default flags: NURL / C / Rust | `rust.native` | 22.806 | 1.0153 |
| `sort_window` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 22.779 | 1.0003 |
| `sort_window` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 22.806 | 1.0122 |
| `sort_window` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 50.597 | 1.0819 |
| `sort_window` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 37.499 | 1.0416 |
| `sort_window` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 39.713 | 1.5345 |
| `sort_window` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 39.060 | 1.2954 |
| `sort_window` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 37.499 | 1.4597 |
| `sort_window` | all thirteen cells | `rust.native.march-native` | 22.779 | 1.0003 |
| `bloom_filter` | native, default flags: NURL / C / Rust | `nurl.native` | 13.430 | 1.1413 |
| `bloom_filter` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 12.915 | 1.0566 |
| `bloom_filter` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 12.784 | 1.1990 |
| `bloom_filter` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 38.032 | 1.0825 |
| `bloom_filter` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 16.737 | 1.1737 |
| `bloom_filter` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 16.737 | 2.2724 |
| `bloom_filter` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 25.195 | 1.6340 |
| `bloom_filter` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 19.643 | 2.1735 |
| `bloom_filter` | all thirteen cells | `nurl.native.dispatch-off` | 12.784 | 1.0102 |
| `hash_join` | native, default flags: NURL / C / Rust | `nurl.native` | 23.222 | 1.1919 |
| `hash_join` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 27.012 | 1.0226 |
| `hash_join` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 23.294 | 1.1882 |
| `hash_join` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 67.871 | 1.0754 |
| `hash_join` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 45.996 | 1.1509 |
| `hash_join` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 45.996 | 1.5868 |
| `hash_join` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 52.937 | 1.2821 |
| `hash_join` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 55.999 | 1.4463 |
| `hash_join` | all thirteen cells | `nurl.native` | 23.222 | 1.0031 |
| `sieve` | native, default flags: NURL / C / Rust | `rust.native` | 37.002 | 1.0030 |
| `sieve` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 34.730 | 1.0049 |
| `sieve` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 36.354 | 1.0178 |
| `sieve` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 56.822 | 1.0581 |
| `sieve` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 43.651 | 1.0438 |
| `sieve` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 43.651 | 1.3773 |
| `sieve` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 45.562 | 1.2471 |
| `sieve` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 48.421 | 1.3470 |
| `sieve` | all thirteen cells | `c.native.march-native` | 34.730 | 1.0049 |
| `fib` | native, default flags: NURL / C / Rust | `rust.native` | 24.554 | 1.1047 |
| `fib` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 24.509 | 1.1127 |
| `fib` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 24.554 | 1.1059 |
| `fib` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 71.814 | 1.0952 |
| `fib` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 39.658 | 1.0468 |
| `fib` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 41.513 | 1.8945 |
| `fib` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 44.547 | 1.6121 |
| `fib` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 39.658 | 2.2422 |
| `fib` | all thirteen cells | `rust.native.march-native` | 24.509 | 1.0018 |
| `collatz` | native, default flags: NURL / C / Rust | `c.native` | 10.094 | 1.0068 |
| `collatz` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 10.178 | 1.0171 |
| `collatz` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 9.994 | 1.0100 |
| `collatz` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 36.192 | 1.0782 |
| `collatz` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 19.506 | 1.1838 |
| `collatz` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 19.506 | 2.0006 |
| `collatz` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 23.105 | 1.5664 |
| `collatz` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 23.090 | 1.8624 |
| `collatz` | all thirteen cells | `nurl.native.dispatch-off` | 9.994 | 1.0100 |
| `matmul` | native, default flags: NURL / C / Rust | `rust.native` | 19.227 | 1.0081 |
| `matmul` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 17.168 | 1.0022 |
| `matmul` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 19.080 | 1.0077 |
| `matmul` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 33.521 | 1.0479 |
| `matmul` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 20.996 | 1.1595 |
| `matmul` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 20.996 | 1.6730 |
| `matmul` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 24.670 | 1.3587 |
| `matmul` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 24.345 | 1.6069 |
| `matmul` | all thirteen cells | `c.native.march-native` | 17.168 | 1.0022 |
| `json_parse` | native, default flags: NURL / C / Rust | `nurl.native` | 4.195 | 1.6188 |
| `json_parse` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 4.119 | 1.7732 |
| `json_parse` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 3.625 | 1.8735 |
| `json_parse` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 23.838 | 1.4418 |
| `json_parse` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 15.133 | 1.1038 |
| `json_parse` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 16.703 | 2.0576 |
| `json_parse` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 15.133 | 1.5752 |
| `json_parse` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 19.393 | 2.1720 |
| `json_parse` | all thirteen cells | `nurl.native.dispatch-off` | 3.625 | 1.1364 |
| `nbody` | native, default flags: NURL / C / Rust | `rust.native` | 25.195 | 1.0910 |
| `nbody` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 26.267 | 1.1950 |
| `nbody` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 25.195 | 1.0882 |
| `nbody` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 51.417 | 1.0689 |
| `nbody` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 35.530 | 1.0198 |
| `nbody` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 40.868 | 1.3449 |
| `nbody` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 36.233 | 1.4191 |
| `nbody` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 35.530 | 1.7586 |
| `nbody` | all thirteen cells | `rust.native` | 25.195 | 1.0426 |
| `safe_record_array` | native, default flags: NURL / C / Rust | `c.native` | 46.286 | 1.0360 |
| `safe_record_array` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 45.374 | 1.0113 |
| `safe_record_array` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 46.286 | 1.0343 |
| `safe_record_array` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 81.095 | 1.0589 |
| `safe_record_array` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 68.561 | 1.0206 |
| `safe_record_array` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 71.022 | 1.3513 |
| `safe_record_array` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 69.974 | 1.1589 |
| `safe_record_array` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 68.561 | 1.2525 |
| `safe_record_array` | all thirteen cells | `nurl.native.march-native` | 45.374 | 1.0113 |
| `payload_state_machine` | native, default flags: NURL / C / Rust | `rust.native` | 61.502 | 1.0184 |
| `payload_state_machine` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 61.872 | 1.0010 |
| `payload_state_machine` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 61.502 | 1.0028 |
| `payload_state_machine` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 109.337 | 1.0196 |
| `payload_state_machine` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 93.041 | 1.0721 |
| `payload_state_machine` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 130.843 | 1.1597 |
| `payload_state_machine` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 93.041 | 1.1751 |
| `payload_state_machine` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 99.746 | 1.1176 |
| `payload_state_machine` | all thirteen cells | `rust.native` | 61.502 | 1.0028 |
| `captured_closure_queue` | native, default flags: NURL / C / Rust | `c.native` | 72.369 | 1.1352 |
| `captured_closure_queue` | native, -march=native: NURL / C / Rust | `c.native.march-native` | 69.137 | 1.1872 |
| `captured_closure_queue` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 72.369 | 1.1352 |
| `captured_closure_queue` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 148.293 | 1.0897 |
| `captured_closure_queue` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 135.041 | 1.0749 |
| `captured_closure_queue` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 147.596 | 1.0949 |
| `captured_closure_queue` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 135.041 | 1.0981 |
| `captured_closure_queue` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 145.154 | 1.1144 |
| `captured_closure_queue` | all thirteen cells | `c.native.march-native` | 69.137 | 1.0467 |
| `dynamic_method_mix` | native, default flags: NURL / C / Rust | `rust.native` | 117.391 | 1.0959 |
| `dynamic_method_mix` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 115.106 | 1.0078 |
| `dynamic_method_mix` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 117.391 | 1.0959 |
| `dynamic_method_mix` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 225.810 | 1.0241 |
| `dynamic_method_mix` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 254.958 | 1.0131 |
| `dynamic_method_mix` | NURL module: wasmtime / nwasm | `nurl.wasm.wasmtime` | 249.427 | 1.0661 |
| `dynamic_method_mix` | C module: wasmtime / nwasm | `c.wasm.wasmtime` | 225.810 | 1.1291 |
| `dynamic_method_mix` | Rust module: wasmtime / nwasm | `rust.wasm.wasmtime` | 231.242 | 1.1170 |
| `dynamic_method_mix` | all thirteen cells | `rust.native.march-native` | 115.106 | 1.0078 |
| `csv_table_pipeline` | native, default flags: NURL / C / Rust | `rust.native` | 71.625 | 1.0215 |
| `csv_table_pipeline` | native, -march=native: NURL / C / Rust | `rust.native.march-native` | 72.044 | 1.0119 |
| `csv_table_pipeline` | native, NURL CPU dispatch off vs C / Rust default flags | `rust.native` | 71.625 | 1.0250 |
| `csv_table_pipeline` | wasm on wasmtime: NURL / C / Rust module | `rust.wasm.wasmtime` | 139.748 | 1.0708 |
| `csv_table_pipeline` | wasm on nwasm: NURL / C / Rust module | `rust.wasm.nwasm` | 117.049 | 1.1132 |
| `csv_table_pipeline` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 139.762 | 1.2385 |
| `csv_table_pipeline` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 130.300 | 1.1485 |
| `csv_table_pipeline` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 117.049 | 1.1939 |
| `csv_table_pipeline` | all thirteen cells | `rust.native` | 71.625 | 1.0058 |
| `chacha20` | native, default flags: NURL / C / Rust | `nurl.native` | 3.913 | 8.1242 |
| `chacha20` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 3.957 | 6.5824 |
| `chacha20` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 11.568 | 2.7480 |
| `chacha20` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 63.399 | 1.0682 |
| `chacha20` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 45.522 | 1.0408 |
| `chacha20` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 45.522 | 1.5278 |
| `chacha20` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 47.377 | 1.3382 |
| `chacha20` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 48.285 | 1.4025 |
| `chacha20` | all thirteen cells | `nurl.native` | 3.913 | 1.0113 |
| `poly1305` | native, default flags: NURL / C / Rust | `nurl.native` | 10.033 | 1.7692 |
| `poly1305` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 9.144 | 1.9545 |
| `poly1305` | native, NURL CPU dispatch off vs C / Rust default flags | `c.native` | 17.750 | 1.0093 |
| `poly1305` | wasm on wasmtime: NURL / C / Rust module | `c.wasm.wasmtime` | 116.821 | 1.0284 |
| `poly1305` | wasm on nwasm: NURL / C / Rust module | `c.wasm.nwasm` | 60.883 | 1.0089 |
| `poly1305` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 62.494 | 1.9225 |
| `poly1305` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 60.883 | 1.9188 |
| `poly1305` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 61.423 | 2.2876 |
| `poly1305` | all thirteen cells | `nurl.native.march-native` | 9.144 | 1.0971 |
| `blake2b` | native, default flags: NURL / C / Rust | `nurl.native` | 42.824 | 1.3790 |
| `blake2b` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 41.480 | 1.3335 |
| `blake2b` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 43.062 | 1.3713 |
| `blake2b` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 98.152 | 1.0064 |
| `blake2b` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 60.539 | 1.3619 |
| `blake2b` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 60.539 | 1.6213 |
| `blake2b` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 82.446 | 1.1981 |
| `blake2b` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 105.788 | 1.2003 |
| `blake2b` | all thirteen cells | `nurl.native.march-native` | 41.480 | 1.0324 |
| `sha512` | native, default flags: NURL / C / Rust | `nurl.native` | 30.876 | 1.1068 |
| `sha512` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 31.250 | 1.0786 |
| `sha512` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 30.722 | 1.1123 |
| `sha512` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 61.417 | 1.0560 |
| `sha512` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 47.505 | 1.0214 |
| `sha512` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 47.505 | 1.2928 |
| `sha512` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 55.343 | 1.1999 |
| `sha512` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 48.522 | 1.3366 |
| `sha512` | all thirteen cells | `nurl.native.dispatch-off` | 30.722 | 1.0050 |
| `x25519` | native, default flags: NURL / C / Rust | `nurl.native` | 27.352 | 1.6544 |
| `x25519` | native, -march=native: NURL / C / Rust | `nurl.native.march-native` | 28.160 | 1.6233 |
| `x25519` | native, NURL CPU dispatch off vs C / Rust default flags | `nurl.native.dispatch-off` | 34.857 | 1.2982 |
| `x25519` | wasm on wasmtime: NURL / C / Rust module | `nurl.wasm.wasmtime` | 251.918 | 1.3406 |
| `x25519` | wasm on nwasm: NURL / C / Rust module | `nurl.wasm.nwasm` | 135.143 | 1.1122 |
| `x25519` | NURL module: wasmtime / nwasm | `nurl.wasm.nwasm` | 135.143 | 1.8641 |
| `x25519` | C module: wasmtime / nwasm | `c.wasm.nwasm` | 150.310 | 2.2469 |
| `x25519` | Rust module: wasmtime / nwasm | `rust.wasm.nwasm` | 153.811 | 2.7346 |
| `x25519` | all thirteen cells | `nurl.native` | 27.352 | 1.0296 |

## Per benchmark

Wall and CPU in ms; `× fastest`: median wall ÷ the row's lowest median wall; peak
RSS: median over the timed runs; floor: median wall of the same cell built from the
empty program, measured in the same rounds.

### `lcg`

20M-step 64-bit LCG + xorshift. Part 12 (`intel-avx512ifma-vaes-sha-adx`). Output: `-7585129161289236796`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 31.798 | 31.711 | 31.935 | 1.0021 | 31.717 | 1416 | 0.576 |
| `nurl.native.dispatch-off` | ok | 5 | 31.804 | 31.676 | 31.897 | 1.0023 | 31.684 | 1416 | 0.508 |
| `nurl.native.march-native` | ok | 5 | 31.730 | 31.702 | 31.962 | 1.0000 | 31.682 | 1416 | 0.531 |
| `c.native` | ok | 5 | 31.758 | 31.746 | 31.781 | 1.0009 | 31.698 | 1692 | 0.564 |
| `c.native.march-native` | ok | 5 | 31.779 | 31.644 | 31.940 | 1.0015 | 31.729 | 1808 | 0.554 |
| `rust.native` | ok | 5 | 31.984 | 31.890 | 32.143 | 1.0080 | 31.820 | 2240 | 0.637 |
| `rust.native.march-native` | ok | 5 | 31.907 | 31.840 | 32.028 | 1.0056 | 31.852 | 2240 | 0.672 |
| `nurl.wasm.wasmtime` | ok | 5 | 50.724 | 48.974 | 53.301 | 1.5986 | 68.974 | 39884 | 6.843 |
| `nurl.wasm.nwasm` | ok | 5 | 34.400 | 33.955 | 35.012 | 1.0841 | 34.293 | 4336 | 1.832 |
| `c.wasm.wasmtime` | ok | 5 | 50.077 | 48.831 | 52.851 | 1.5782 | 61.607 | 40076 | 5.241 |
| `c.wasm.nwasm` | ok | 5 | 36.697 | 36.604 | 37.274 | 1.1565 | 36.468 | 6280 | 1.234 |
| `rust.wasm.wasmtime` | ok | 5 | 57.185 | 55.475 | 60.225 | 1.8022 | 106.687 | 40980 | 23.482 |
| `rust.wasm.nwasm` | ok | 5 | 37.046 | 36.506 | 37.612 | 1.1675 | 36.879 | 6908 | 2.446 |

### `packet_classifier`

25M unpredictable branches. Part 15 (`intel-avx512ifma-vaes-sha-adx`). Output: `4205972061`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 51.890 | 51.794 | 52.016 | 1.2422 | 51.749 | 1416 | 0.535 |
| `nurl.native.dispatch-off` | ok | 5 | 51.885 | 51.780 | 52.009 | 1.2421 | 51.726 | 1416 | 0.498 |
| `nurl.native.march-native` | ok | 5 | 56.708 | 56.623 | 56.727 | 1.3576 | 56.550 | 1416 | 0.558 |
| `c.native` | ok | 5 | 55.526 | 55.393 | 55.623 | 1.3293 | 55.360 | 1804 | 0.593 |
| `c.native.march-native` | ok | 5 | 56.542 | 56.420 | 56.794 | 1.3536 | 56.454 | 1840 | 0.559 |
| `rust.native` | ok | 5 | 55.625 | 55.480 | 55.683 | 1.3316 | 55.426 | 2116 | 0.635 |
| `rust.native.march-native` | ok | 5 | 57.092 | 56.747 | 57.331 | 1.3668 | 57.035 | 2040 | 0.701 |
| `nurl.wasm.wasmtime` | ok | 5 | 60.858 | 58.032 | 61.462 | 1.4569 | 78.828 | 43544 | 7.084 |
| `nurl.wasm.nwasm` | ok | 5 | 41.772 | 41.731 | 41.879 | 1.0000 | 41.615 | 4416 | 1.537 |
| `c.wasm.wasmtime` | ok | 5 | 57.527 | 56.854 | 58.084 | 1.3772 | 69.619 | 43048 | 3.702 |
| `c.wasm.nwasm` | ok | 5 | 44.530 | 44.394 | 44.749 | 1.0660 | 44.355 | 6284 | 1.196 |
| `rust.wasm.wasmtime` | ok | 5 | 65.805 | 63.348 | 70.169 | 1.5753 | 116.717 | 40780 | 22.607 |
| `rust.wasm.nwasm` | ok | 5 | 44.921 | 44.657 | 45.458 | 1.0754 | 44.713 | 6976 | 2.367 |

### `ring_write`

20M ring-buffer stores. Part 19 (`intel-avx512ifma-vaes-sha-adx`). Output: `8299504528805184357`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 34.913 | 34.582 | 34.958 | 1.0340 | 34.708 | 1416 | 0.559 |
| `nurl.native.dispatch-off` | ok | 5 | 34.712 | 34.555 | 34.809 | 1.0281 | 34.550 | 1416 | 0.572 |
| `nurl.native.march-native` | ok | 5 | 33.776 | 33.413 | 33.996 | 1.0004 | 33.509 | 1416 | 0.657 |
| `c.native` | ok | 5 | 35.190 | 35.164 | 35.417 | 1.0422 | 35.132 | 1716 | 0.587 |
| `c.native.march-native` | ok | 5 | 34.583 | 34.340 | 34.727 | 1.0243 | 34.435 | 1716 | 0.619 |
| `rust.native` | ok | 5 | 34.772 | 34.664 | 34.926 | 1.0298 | 34.694 | 2128 | 0.728 |
| `rust.native.march-native` | ok | 5 | 33.764 | 33.526 | 33.908 | 1.0000 | 33.581 | 2124 | 0.690 |
| `nurl.wasm.wasmtime` | ok | 5 | 62.047 | 61.268 | 62.944 | 1.8377 | 80.376 | 43276 | 7.929 |
| `nurl.wasm.nwasm` | ok | 5 | 39.141 | 38.933 | 39.486 | 1.1592 | 39.053 | 4376 | 1.583 |
| `c.wasm.wasmtime` | ok | 5 | 60.013 | 59.403 | 60.253 | 1.7774 | 72.829 | 40428 | 5.014 |
| `c.wasm.nwasm` | ok | 5 | 41.216 | 41.100 | 41.594 | 1.2207 | 41.091 | 6308 | 1.235 |
| `rust.wasm.wasmtime` | ok | 5 | 66.951 | 66.607 | 68.431 | 1.9829 | 119.296 | 40676 | 24.965 |
| `rust.wasm.nwasm` | ok | 5 | 41.747 | 41.324 | 41.934 | 1.2364 | 41.545 | 6956 | 2.603 |

### `histogram_bins`

20M binned increments. Part 10 (`intel-avx512ifma-vaes-sha-adx`). Output: `1215643728`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 32.889 | 32.789 | 33.005 | 1.0162 | 32.798 | 1416 | 0.519 |
| `nurl.native.dispatch-off` | ok | 5 | 32.795 | 32.740 | 32.959 | 1.0133 | 32.743 | 1416 | 0.496 |
| `nurl.native.march-native` | ok | 5 | 32.363 | 32.285 | 32.596 | 1.0000 | 32.307 | 1416 | 0.539 |
| `c.native` | ok | 5 | 33.003 | 32.926 | 33.024 | 1.0198 | 32.866 | 1840 | 0.547 |
| `c.native.march-native` | ok | 5 | 32.407 | 32.386 | 32.580 | 1.0014 | 32.350 | 1700 | 0.543 |
| `rust.native` | ok | 5 | 32.971 | 32.919 | 33.105 | 1.0188 | 32.902 | 2040 | 0.639 |
| `rust.native.march-native` | ok | 5 | 32.543 | 32.451 | 32.666 | 1.0056 | 32.453 | 2104 | 0.679 |
| `nurl.wasm.wasmtime` | ok | 5 | 59.833 | 57.406 | 62.105 | 1.8488 | 78.773 | 40836 | 6.708 |
| `nurl.wasm.nwasm` | ok | 5 | 35.189 | 35.156 | 36.330 | 1.0873 | 35.090 | 4368 | 1.508 |
| `c.wasm.wasmtime` | ok | 5 | 58.250 | 57.317 | 59.105 | 1.7999 | 69.885 | 40388 | 4.519 |
| `c.wasm.nwasm` | ok | 5 | 39.142 | 37.792 | 39.309 | 1.2095 | 39.073 | 6344 | 1.333 |
| `rust.wasm.wasmtime` | ok | 5 | 64.371 | 63.431 | 65.887 | 1.9890 | 116.914 | 43992 | 22.319 |
| `rust.wasm.nwasm` | ok | 5 | 38.103 | 37.955 | 38.515 | 1.1773 | 37.918 | 6964 | 2.329 |

### `prefix_scan`

1M 16-wide prefix scans. Part 18 (`amd-avx512ifma-vaes-sha-adx`). Output: `492982549`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 15.106 | 14.881 | 15.374 | 2.0532 | 15.024 | 1412 | 0.546 |
| `nurl.native.dispatch-off` | ok | 5 | 14.863 | 14.785 | 15.148 | 2.0201 | 14.803 | 1416 | 0.533 |
| `nurl.native.march-native` | ok | 5 | 14.958 | 14.821 | 15.220 | 2.0330 | 14.885 | 1416 | 0.597 |
| `c.native` | ok | 5 | 15.164 | 14.860 | 15.341 | 2.0611 | 15.077 | 1792 | 0.583 |
| `c.native.march-native` | ok | 5 | 15.223 | 14.892 | 15.446 | 2.0691 | 15.141 | 1800 | 0.599 |
| `rust.native` | ok | 5 | 15.118 | 15.028 | 15.168 | 2.0548 | 15.024 | 2104 | 0.714 |
| `rust.native.march-native` | ok | 5 | 15.074 | 15.065 | 15.554 | 2.0487 | 15.016 | 2128 | 0.887 |
| `nurl.wasm.wasmtime` | ok | 5 | 22.240 | 21.686 | 23.509 | 3.0228 | 35.815 | 42592 | 6.576 |
| `nurl.wasm.nwasm` | ok | 5 | 7.358 | 7.219 | 7.934 | 1.0000 | 7.252 | 3224 | 1.799 |
| `c.wasm.wasmtime` | ok | 5 | 21.964 | 21.120 | 24.377 | 2.9852 | 32.216 | 41968 | 4.918 |
| `c.wasm.nwasm` | ok | 5 | 11.893 | 10.539 | 12.688 | 1.6164 | 11.689 | 5524 | 1.546 |
| `rust.wasm.wasmtime` | ok | 5 | 25.907 | 24.644 | 27.013 | 3.5211 | 66.623 | 39908 | 19.751 |
| `rust.wasm.nwasm` | ok | 5 | 11.417 | 10.553 | 11.704 | 1.5517 | 11.321 | 5780 | 2.493 |

### `binary_search`

5M lower-bound searches. Part 0 (`amd-avx512ifma-vaes-sha-adx`). Output: `805907445`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 31.529 | 31.376 | 33.002 | 1.4732 | 31.419 | 1416 | 0.641 |
| `nurl.native.dispatch-off` | ok | 5 | 31.634 | 31.526 | 32.537 | 1.4781 | 31.524 | 1416 | 0.675 |
| `nurl.native.march-native` | ok | 5 | 26.248 | 25.201 | 27.718 | 1.2264 | 26.139 | 1416 | 0.637 |
| `c.native` | ok | 5 | 25.672 | 25.324 | 26.372 | 1.1995 | 25.589 | 1792 | 0.706 |
| `c.native.march-native` | ok | 5 | 21.402 | 20.552 | 21.997 | 1.0000 | 21.280 | 1768 | 0.700 |
| `rust.native` | ok | 5 | 31.318 | 30.987 | 31.432 | 1.4633 | 31.234 | 2028 | 0.877 |
| `rust.native.march-native` | ok | 5 | 25.406 | 24.683 | 26.233 | 1.1871 | 25.319 | 2140 | 0.860 |
| `nurl.wasm.wasmtime` | ok | 5 | 75.763 | 75.597 | 81.638 | 3.5400 | 96.213 | 40936 | 8.854 |
| `nurl.wasm.nwasm` | ok | 5 | 46.494 | 45.269 | 51.297 | 2.1724 | 46.343 | 4416 | 2.002 |
| `c.wasm.wasmtime` | ok | 5 | 76.716 | 75.531 | 79.076 | 3.5845 | 91.212 | 43888 | 5.193 |
| `c.wasm.nwasm` | ok | 5 | 49.773 | 48.735 | 57.256 | 2.3257 | 49.662 | 6316 | 1.799 |
| `rust.wasm.wasmtime` | ok | 5 | 80.454 | 79.016 | 86.078 | 3.7592 | 139.613 | 40704 | 27.462 |
| `rust.wasm.nwasm` | ok | 5 | 54.012 | 52.862 | 59.453 | 2.5237 | 53.851 | 7004 | 3.443 |

### `sort_window`

2M 8-element bubble sorts. Part 23 (`amd-avx512ifma-vaes-sha-adx`). Output: `2815490238`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 23.154 | 23.082 | 23.769 | 1.0165 | 23.085 | 1416 | 0.589 |
| `nurl.native.dispatch-off` | ok | 5 | 23.084 | 22.978 | 24.064 | 1.0134 | 23.024 | 1416 | 0.753 |
| `nurl.native.march-native` | ok | 5 | 22.785 | 22.551 | 22.961 | 1.0003 | 22.675 | 1416 | 0.593 |
| `c.native` | ok | 5 | 40.358 | 38.148 | 42.072 | 1.7717 | 40.271 | 1708 | 0.628 |
| `c.native.march-native` | ok | 5 | 43.884 | 42.283 | 45.190 | 1.9265 | 43.813 | 1692 | 0.647 |
| `rust.native` | ok | 5 | 22.806 | 22.744 | 22.842 | 1.0012 | 22.729 | 2088 | 0.785 |
| `rust.native.march-native` | ok | 5 | 22.779 | 22.684 | 23.696 | 1.0000 | 22.675 | 2160 | 0.831 |
| `nurl.wasm.wasmtime` | ok | 5 | 60.939 | 56.367 | 68.011 | 2.6752 | 79.990 | 43380 | 8.134 |
| `nurl.wasm.nwasm` | ok | 5 | 39.713 | 38.061 | 47.328 | 1.7434 | 39.623 | 4388 | 1.987 |
| `c.wasm.wasmtime` | ok | 5 | 50.597 | 48.729 | 53.309 | 2.2212 | 65.172 | 42796 | 4.638 |
| `c.wasm.nwasm` | ok | 5 | 39.060 | 38.772 | 39.422 | 1.7148 | 38.943 | 6280 | 1.622 |
| `rust.wasm.wasmtime` | ok | 5 | 54.739 | 53.475 | 57.718 | 2.4031 | 111.626 | 40620 | 25.009 |
| `rust.wasm.nwasm` | ok | 5 | 37.499 | 37.169 | 38.240 | 1.6462 | 37.419 | 6952 | 3.147 |

### `bloom_filter`

4M Bloom-filter queries. Part 2 (`amd-avx512ifma-vaes-sha-adx`). Output: `2351703`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 13.430 | 12.935 | 13.596 | 1.0505 | 13.302 | 1416 | 0.639 |
| `nurl.native.dispatch-off` | ok | 5 | 12.784 | 12.753 | 13.678 | 1.0000 | 12.712 | 1416 | 0.695 |
| `nurl.native.march-native` | ok | 5 | 13.885 | 12.779 | 14.363 | 1.0861 | 13.819 | 1416 | 0.625 |
| `c.native` | ok | 5 | 15.328 | 15.210 | 15.469 | 1.1990 | 15.216 | 1816 | 0.646 |
| `c.native.march-native` | ok | 5 | 13.646 | 12.655 | 14.960 | 1.0674 | 13.530 | 1828 | 0.715 |
| `rust.native` | ok | 5 | 15.534 | 15.431 | 15.938 | 1.2151 | 15.444 | 2148 | 0.805 |
| `rust.native.march-native` | ok | 5 | 12.915 | 12.453 | 13.465 | 1.0102 | 12.782 | 2124 | 0.822 |
| `nurl.wasm.wasmtime` | ok | 5 | 38.032 | 37.180 | 44.076 | 2.9748 | 57.296 | 43212 | 8.001 |
| `nurl.wasm.nwasm` | ok | 5 | 16.737 | 14.883 | 21.201 | 1.3091 | 16.653 | 3336 | 2.023 |
| `c.wasm.wasmtime` | ok | 5 | 41.169 | 36.061 | 50.482 | 3.2203 | 55.060 | 39764 | 5.609 |
| `c.wasm.nwasm` | ok | 5 | 25.195 | 19.701 | 26.586 | 1.9708 | 25.062 | 5492 | 1.753 |
| `rust.wasm.wasmtime` | ok | 5 | 42.695 | 40.681 | 47.744 | 3.3396 | 98.856 | 39360 | 24.667 |
| `rust.wasm.nwasm` | ok | 5 | 19.643 | 19.466 | 25.079 | 1.5365 | 19.466 | 5800 | 3.513 |

### `hash_join`

5M hash-table probes. Part 9 (`intel-avx512ifma-vaes-sha-adx`). Output: `6152419568754618368`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 23.222 | 23.101 | 24.714 | 1.0000 | 23.115 | 1424 | 0.635 |
| `nurl.native.dispatch-off` | ok | 5 | 23.294 | 23.044 | 24.982 | 1.0031 | 23.219 | 1424 | 0.747 |
| `nurl.native.march-native` | ok | 5 | 28.907 | 27.753 | 30.000 | 1.2448 | 28.797 | 1420 | 0.615 |
| `c.native` | ok | 5 | 27.678 | 27.645 | 30.458 | 1.1919 | 27.578 | 1800 | 0.629 |
| `c.native.march-native` | ok | 5 | 27.622 | 26.640 | 28.510 | 1.1895 | 27.544 | 1812 | 0.657 |
| `rust.native` | ok | 5 | 27.740 | 27.698 | 27.956 | 1.1946 | 27.661 | 2164 | 0.716 |
| `rust.native.march-native` | ok | 5 | 27.012 | 26.776 | 27.485 | 1.1632 | 26.921 | 2244 | 0.777 |
| `nurl.wasm.wasmtime` | ok | 5 | 72.986 | 70.018 | 88.539 | 3.1429 | 98.842 | 41524 | 8.204 |
| `nurl.wasm.nwasm` | ok | 5 | 45.996 | 43.644 | 61.144 | 1.9807 | 44.320 | 4684 | 2.605 |
| `c.wasm.wasmtime` | ok | 5 | 67.871 | 63.311 | 74.332 | 2.9227 | 88.578 | 40108 | 5.248 |
| `c.wasm.nwasm` | ok | 5 | 52.937 | 50.802 | 62.614 | 2.2796 | 52.839 | 6424 | 1.499 |
| `rust.wasm.wasmtime` | ok | 5 | 80.992 | 73.842 | 94.086 | 3.4877 | 155.552 | 40864 | 29.187 |
| `rust.wasm.nwasm` | ok | 5 | 55.999 | 46.465 | 63.698 | 2.4114 | 55.201 | 6952 | 2.928 |

### `sieve`

Sieve of Eratosthenes to 10M. Part 22 (`intel-avx512ifma-vaes-sha-adx`). Output: `664579`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 37.112 | 36.888 | 38.040 | 1.0686 | 37.039 | 11272 | 0.560 |
| `nurl.native.dispatch-off` | ok | 5 | 36.354 | 36.184 | 36.953 | 1.0468 | 36.276 | 11272 | 0.538 |
| `nurl.native.march-native` | ok | 5 | 34.901 | 34.343 | 36.000 | 1.0049 | 34.832 | 11272 | 0.654 |
| `c.native` | ok | 5 | 37.521 | 36.570 | 37.680 | 1.0804 | 37.436 | 11556 | 0.535 |
| `c.native.march-native` | ok | 5 | 34.730 | 33.735 | 35.220 | 1.0000 | 34.644 | 11548 | 0.574 |
| `rust.native` | ok | 5 | 37.002 | 36.262 | 37.428 | 1.0654 | 36.934 | 11884 | 0.672 |
| `rust.native.march-native` | ok | 5 | 35.137 | 33.960 | 35.931 | 1.0117 | 35.076 | 11860 | 0.675 |
| `nurl.wasm.wasmtime` | ok | 5 | 60.122 | 58.333 | 66.735 | 1.7311 | 77.880 | 52660 | 6.816 |
| `nurl.wasm.nwasm` | ok | 5 | 43.651 | 41.465 | 46.238 | 1.2569 | 43.582 | 14192 | 1.613 |
| `c.wasm.wasmtime` | ok | 5 | 56.822 | 56.407 | 59.767 | 1.6361 | 69.993 | 49580 | 3.806 |
| `c.wasm.nwasm` | ok | 5 | 45.562 | 44.411 | 49.075 | 1.3119 | 45.485 | 16200 | 1.389 |
| `rust.wasm.wasmtime` | ok | 5 | 65.224 | 62.436 | 67.964 | 1.8780 | 116.064 | 53256 | 23.987 |
| `rust.wasm.nwasm` | ok | 5 | 48.421 | 44.632 | 49.363 | 1.3942 | 48.254 | 16700 | 2.314 |

### `fib`

Recursive fib(35). Part 8 (`amd-avx2-vaes-sha-adx`). Output: `9227465`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 27.124 | 27.038 | 30.596 | 1.1067 | 27.049 | 1416 | 0.696 |
| `nurl.native.dispatch-off` | ok | 5 | 27.154 | 26.993 | 29.221 | 1.1079 | 27.054 | 1416 | 0.738 |
| `nurl.native.march-native` | ok | 5 | 27.862 | 27.058 | 29.522 | 1.1368 | 27.789 | 1416 | 0.695 |
| `c.native` | ok | 5 | 27.276 | 27.164 | 27.689 | 1.1129 | 27.187 | 1696 | 0.766 |
| `c.native.march-native` | ok | 5 | 27.270 | 27.161 | 29.314 | 1.1127 | 27.189 | 1708 | 0.734 |
| `rust.native` | ok | 5 | 24.554 | 24.421 | 25.202 | 1.0018 | 24.471 | 2192 | 0.948 |
| `rust.native.march-native` | ok | 5 | 24.509 | 24.321 | 26.114 | 1.0000 | 24.395 | 2140 | 0.967 |
| `nurl.wasm.wasmtime` | ok | 5 | 78.648 | 72.827 | 79.005 | 3.2090 | 102.938 | 43992 | 10.674 |
| `nurl.wasm.nwasm` | ok | 5 | 41.513 | 36.583 | 46.180 | 1.6938 | 40.945 | 4392 | 2.598 |
| `c.wasm.wasmtime` | ok | 5 | 71.814 | 69.268 | 76.106 | 2.9301 | 89.347 | 40200 | 5.505 |
| `c.wasm.nwasm` | ok | 5 | 44.547 | 42.274 | 57.148 | 1.8176 | 42.703 | 6336 | 2.119 |
| `rust.wasm.wasmtime` | ok | 5 | 88.920 | 77.232 | 92.000 | 3.6281 | 163.300 | 43204 | 33.741 |
| `rust.wasm.nwasm` | ok | 5 | 39.658 | 38.759 | 40.273 | 1.6181 | 39.554 | 6976 | 5.173 |

### `collatz`

Longest Collatz chain below 100k. Part 5 (`amd-avx512ifma-vaes-sha-adx`). Output: `350`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 10.499 | 10.223 | 10.691 | 1.0506 | 10.311 | 1416 | 0.704 |
| `nurl.native.dispatch-off` | ok | 5 | 9.994 | 9.875 | 10.532 | 1.0000 | 9.927 | 1416 | 0.702 |
| `nurl.native.march-native` | ok | 5 | 10.178 | 9.965 | 10.990 | 1.0184 | 10.097 | 1416 | 0.579 |
| `c.native` | ok | 5 | 10.094 | 9.995 | 10.507 | 1.0100 | 10.001 | 1812 | 0.639 |
| `c.native.march-native` | ok | 5 | 10.393 | 10.021 | 10.776 | 1.0399 | 10.323 | 1792 | 0.686 |
| `rust.native` | ok | 5 | 10.162 | 10.088 | 10.850 | 1.0168 | 10.083 | 2140 | 0.775 |
| `rust.native.march-native` | ok | 5 | 10.352 | 10.109 | 11.259 | 1.0358 | 10.244 | 2220 | 0.827 |
| `nurl.wasm.wasmtime` | ok | 5 | 39.023 | 38.286 | 39.723 | 3.9046 | 55.993 | 39916 | 7.760 |
| `nurl.wasm.nwasm` | ok | 5 | 19.506 | 18.451 | 19.899 | 1.9517 | 19.412 | 3352 | 2.069 |
| `c.wasm.wasmtime` | ok | 5 | 36.192 | 35.914 | 38.805 | 3.6213 | 49.931 | 39704 | 4.662 |
| `c.wasm.nwasm` | ok | 5 | 23.105 | 22.415 | 24.949 | 2.3118 | 23.000 | 5532 | 1.543 |
| `rust.wasm.wasmtime` | ok | 5 | 43.003 | 42.145 | 44.135 | 4.3028 | 99.415 | 41844 | 25.675 |
| `rust.wasm.nwasm` | ok | 5 | 23.090 | 22.137 | 24.202 | 2.3104 | 22.949 | 6568 | 3.081 |

### `matmul`

256x256 integer matrix product. Part 13 (`amd-avx512ifma-vaes-sha-adx`). Output: `393199`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 19.524 | 18.971 | 20.280 | 1.1372 | 19.461 | 2952 | 0.563 |
| `nurl.native.dispatch-off` | ok | 5 | 19.080 | 18.807 | 19.209 | 1.1113 | 19.021 | 2952 | 0.697 |
| `nurl.native.march-native` | ok | 5 | 17.206 | 16.884 | 17.677 | 1.0022 | 17.131 | 2956 | 0.680 |
| `c.native` | ok | 5 | 19.382 | 19.067 | 20.420 | 1.1290 | 19.316 | 3328 | 0.585 |
| `c.native.march-native` | ok | 5 | 17.168 | 17.065 | 17.562 | 1.0000 | 17.104 | 3348 | 0.584 |
| `rust.native` | ok | 5 | 19.227 | 18.725 | 21.068 | 1.1199 | 19.169 | 3640 | 0.768 |
| `rust.native.march-native` | ok | 5 | 17.287 | 16.917 | 17.398 | 1.0069 | 17.178 | 3644 | 0.821 |
| `nurl.wasm.wasmtime` | ok | 5 | 35.125 | 34.471 | 36.153 | 2.0459 | 49.757 | 41752 | 6.821 |
| `nurl.wasm.nwasm` | ok | 5 | 20.996 | 20.811 | 22.351 | 1.2229 | 20.924 | 6040 | 1.817 |
| `c.wasm.wasmtime` | ok | 5 | 33.521 | 33.149 | 34.928 | 1.9525 | 44.605 | 41200 | 4.762 |
| `c.wasm.nwasm` | ok | 5 | 24.670 | 23.955 | 26.029 | 1.4370 | 24.318 | 7964 | 1.423 |
| `rust.wasm.wasmtime` | ok | 5 | 39.119 | 36.386 | 40.584 | 2.2786 | 80.498 | 40952 | 18.669 |
| `rust.wasm.nwasm` | ok | 5 | 24.345 | 23.805 | 25.404 | 1.4180 | 24.281 | 8536 | 2.699 |

### `json_parse`

20 parses of a 64 KB document. Part 11 (`intel-avx512ifma-vaes-sha-adx`). Output: `20`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 4.195 | 3.543 | 4.770 | 1.1573 | 4.120 | 2080 | 0.526 |
| `nurl.native.dispatch-off` | ok | 5 | 3.625 | 3.519 | 4.526 | 1.0000 | 3.559 | 2080 | 0.516 |
| `nurl.native.march-native` | ok | 5 | 4.119 | 3.782 | 4.906 | 1.1364 | 4.055 | 2080 | 0.523 |
| `c.native` | ok | 5 | 6.791 | 6.478 | 8.179 | 1.8735 | 6.748 | 2208 | 0.442 |
| `c.native.march-native` | ok | 5 | 7.304 | 6.438 | 8.261 | 2.0151 | 7.138 | 2220 | 0.531 |
| `rust.native` | ok | 5 | 9.351 | 9.067 | 10.253 | 2.5801 | 9.299 | 2764 | 0.660 |
| `rust.native.march-native` | ok | 5 | 9.643 | 9.199 | 11.555 | 2.6605 | 9.557 | 2772 | 0.650 |
| `nurl.wasm.wasmtime` | ok | 5 | 34.368 | 31.503 | 44.017 | 9.4821 | 80.183 | 45676 | 6.743 |
| `nurl.wasm.nwasm` | ok | 5 | 16.703 | 16.486 | 16.805 | 4.6083 | 16.571 | 5444 | 1.555 |
| `c.wasm.wasmtime` | ok | 5 | 23.838 | 22.762 | 27.228 | 6.5768 | 51.385 | 44760 | 4.050 |
| `c.wasm.nwasm` | ok | 5 | 15.133 | 12.312 | 17.140 | 4.1751 | 15.071 | 6684 | 1.206 |
| `rust.wasm.wasmtime` | ok | 5 | 42.121 | 39.668 | 49.113 | 11.6212 | 113.753 | 42952 | 24.644 |
| `rust.wasm.nwasm` | ok | 5 | 19.393 | 17.899 | 25.359 | 5.3505 | 19.217 | 7380 | 2.148 |

### `nbody`

500k n-body integration steps. Part 14 (`intel-avx512ifma-vaes-sha-adx`). Output: `4595260366167553674`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 27.488 | 27.327 | 28.417 | 1.0910 | 27.433 | 1416 | 0.478 |
| `nurl.native.dispatch-off` | ok | 5 | 27.417 | 27.244 | 28.655 | 1.0882 | 27.373 | 1416 | 0.465 |
| `nurl.native.march-native` | ok | 5 | 32.035 | 31.594 | 32.657 | 1.2715 | 31.990 | 1416 | 0.488 |
| `c.native` | ok | 5 | 28.493 | 28.248 | 33.736 | 1.1309 | 28.331 | 1696 | 0.498 |
| `c.native.march-native` | ok | 5 | 31.390 | 30.913 | 31.872 | 1.2459 | 31.338 | 1832 | 0.498 |
| `rust.native` | ok | 5 | 25.195 | 25.132 | 26.336 | 1.0000 | 25.140 | 2132 | 0.605 |
| `rust.native.march-native` | ok | 5 | 26.267 | 25.514 | 26.885 | 1.0426 | 26.164 | 2204 | 0.613 |
| `nurl.wasm.wasmtime` | ok | 5 | 54.961 | 49.198 | 57.012 | 2.1814 | 75.466 | 40516 | 8.413 |
| `nurl.wasm.nwasm` | ok | 5 | 40.868 | 33.118 | 41.568 | 1.6221 | 40.776 | 4524 | 1.916 |
| `c.wasm.wasmtime` | ok | 5 | 51.417 | 46.265 | 58.362 | 2.0408 | 63.411 | 40500 | 4.979 |
| `c.wasm.nwasm` | ok | 5 | 36.233 | 33.919 | 40.487 | 1.4381 | 36.159 | 6368 | 1.193 |
| `rust.wasm.wasmtime` | ok | 5 | 62.482 | 54.834 | 67.312 | 2.4800 | 122.284 | 43520 | 28.433 |
| `rust.wasm.nwasm` | ok | 5 | 35.530 | 34.335 | 42.593 | 1.4102 | 35.480 | 7004 | 2.413 |

### `safe_record_array`

10M by-value record updates in a Vec. Part 20 (`amd-avx512ifma-vaes-sha-adx`). Output: `7272179836431339923`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 47.953 | 47.849 | 48.826 | 1.0568 | 47.859 | 1560 | 0.587 |
| `nurl.native.dispatch-off` | ok | 5 | 47.874 | 47.792 | 48.893 | 1.0551 | 47.770 | 1560 | 0.576 |
| `nurl.native.march-native` | ok | 5 | 45.374 | 44.428 | 46.107 | 1.0000 | 45.254 | 1560 | 0.608 |
| `c.native` | ok | 5 | 46.286 | 46.264 | 46.844 | 1.0201 | 46.213 | 1820 | 0.640 |
| `c.native.march-native` | ok | 5 | 45.889 | 45.848 | 47.187 | 1.0113 | 45.790 | 1816 | 0.635 |
| `rust.native` | ok | 5 | 55.888 | 55.740 | 55.942 | 1.2317 | 55.772 | 2260 | 0.821 |
| `rust.native.march-native` | ok | 5 | 57.541 | 57.521 | 59.346 | 1.2681 | 57.450 | 2300 | 0.831 |
| `nurl.wasm.wasmtime` | ok | 5 | 95.973 | 88.560 | 100.510 | 2.1151 | 128.705 | 42020 | 7.707 |
| `nurl.wasm.nwasm` | ok | 5 | 71.022 | 68.687 | 78.855 | 1.5653 | 70.927 | 4784 | 1.925 |
| `c.wasm.wasmtime` | ok | 5 | 81.095 | 79.509 | 84.828 | 1.7873 | 94.944 | 40820 | 5.039 |
| `c.wasm.nwasm` | ok | 5 | 69.974 | 69.021 | 75.640 | 1.5421 | 69.884 | 6536 | 1.550 |
| `rust.wasm.wasmtime` | ok | 5 | 85.873 | 85.469 | 93.988 | 1.8926 | 146.139 | 44004 | 23.717 |
| `rust.wasm.nwasm` | ok | 5 | 68.561 | 67.997 | 75.107 | 1.5110 | 68.446 | 7032 | 3.351 |

### `payload_state_machine`

10M events through an enum/result state machine. Part 16 (`amd-avx512ifma-vaes-sha-adx`). Output: `7410019181044824385`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 62.634 | 61.964 | 67.636 | 1.0184 | 62.547 | 1428 | 0.616 |
| `nurl.native.dispatch-off` | ok | 5 | 61.677 | 60.515 | 67.480 | 1.0028 | 61.581 | 1428 | 0.649 |
| `nurl.native.march-native` | ok | 5 | 63.471 | 62.748 | 65.365 | 1.0320 | 63.397 | 1428 | 0.585 |
| `c.native` | ok | 5 | 63.324 | 62.197 | 65.603 | 1.0296 | 63.233 | 1804 | 0.585 |
| `c.native.march-native` | ok | 5 | 61.872 | 61.369 | 62.913 | 1.0060 | 61.803 | 1804 | 0.616 |
| `rust.native` | ok | 5 | 61.502 | 58.481 | 65.121 | 1.0000 | 61.427 | 2156 | 0.799 |
| `rust.native.march-native` | ok | 5 | 61.934 | 60.026 | 62.085 | 1.0070 | 61.836 | 2176 | 0.799 |
| `nurl.wasm.wasmtime` | ok | 5 | 151.744 | 149.705 | 154.759 | 2.4673 | 174.326 | 41884 | 6.719 |
| `nurl.wasm.nwasm` | ok | 5 | 130.843 | 128.415 | 136.456 | 2.1275 | 130.774 | 4668 | 1.829 |
| `c.wasm.wasmtime` | ok | 5 | 109.337 | 106.871 | 113.768 | 1.7778 | 120.788 | 43984 | 4.217 |
| `c.wasm.nwasm` | ok | 5 | 93.041 | 88.376 | 95.715 | 1.5128 | 92.945 | 6420 | 1.416 |
| `rust.wasm.wasmtime` | ok | 5 | 111.479 | 107.981 | 113.719 | 1.8126 | 156.610 | 40600 | 20.426 |
| `rust.wasm.nwasm` | ok | 5 | 99.746 | 96.448 | 100.947 | 1.6218 | 99.607 | 6928 | 2.771 |

### `captured_closure_queue`

10M calls through a queue of 16 closures. Part 3 (`intel-avx512ifma-vaes-sha-adx`). Output: `1139091110298229923`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 83.280 | 83.024 | 83.756 | 1.2046 | 82.973 | 1432 | 0.689 |
| `nurl.native.dispatch-off` | ok | 5 | 83.239 | 82.928 | 83.566 | 1.2040 | 82.998 | 1432 | 0.568 |
| `nurl.native.march-native` | ok | 5 | 83.442 | 83.228 | 83.750 | 1.2069 | 83.322 | 1436 | 0.687 |
| `c.native` | ok | 5 | 72.369 | 72.286 | 72.648 | 1.0467 | 72.306 | 1828 | 0.603 |
| `c.native.march-native` | ok | 5 | 69.137 | 68.904 | 69.363 | 1.0000 | 68.924 | 1712 | 0.707 |
| `rust.native` | ok | 5 | 82.154 | 81.909 | 83.040 | 1.1883 | 81.914 | 2236 | 0.732 |
| `rust.native.march-native` | ok | 5 | 82.080 | 81.695 | 82.416 | 1.1872 | 81.945 | 2164 | 0.718 |
| `nurl.wasm.wasmtime` | ok | 5 | 161.599 | 158.494 | 166.745 | 2.3374 | 196.602 | 44968 | 7.355 |
| `nurl.wasm.nwasm` | ok | 5 | 147.596 | 146.550 | 152.693 | 2.1348 | 147.369 | 4732 | 1.716 |
| `c.wasm.wasmtime` | ok | 5 | 148.293 | 144.579 | 150.515 | 2.1449 | 167.660 | 41604 | 4.101 |
| `c.wasm.nwasm` | ok | 5 | 135.041 | 134.699 | 139.492 | 1.9532 | 134.824 | 6448 | 1.334 |
| `rust.wasm.wasmtime` | ok | 5 | 161.759 | 159.983 | 165.337 | 2.3397 | 218.417 | 41432 | 24.825 |
| `rust.wasm.nwasm` | ok | 5 | 145.154 | 144.350 | 148.738 | 2.0995 | 144.851 | 6872 | 2.618 |

### `dynamic_method_mix`

10M two-method calls on 64 trait objects. Part 7 (`amd-avx2-vaes-sha-adx`). Output: `1376727108579200197`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 143.069 | 137.599 | 145.632 | 1.2429 | 142.970 | 1436 | 0.754 |
| `nurl.native.dispatch-off` | ok | 5 | 141.483 | 139.817 | 144.082 | 1.2291 | 141.351 | 1436 | 0.701 |
| `nurl.native.march-native` | ok | 5 | 118.582 | 117.647 | 123.908 | 1.0302 | 118.475 | 1436 | 0.708 |
| `c.native` | ok | 5 | 128.644 | 125.285 | 134.136 | 1.1176 | 128.554 | 1708 | 0.795 |
| `c.native.march-native` | ok | 5 | 116.009 | 115.751 | 123.419 | 1.0078 | 115.900 | 1844 | 0.828 |
| `rust.native` | ok | 5 | 117.391 | 113.969 | 118.299 | 1.0198 | 117.260 | 2260 | 0.964 |
| `rust.native.march-native` | ok | 5 | 115.106 | 114.490 | 116.229 | 1.0000 | 114.962 | 2172 | 0.951 |
| `nurl.wasm.wasmtime` | ok | 5 | 249.427 | 243.785 | 252.178 | 2.1669 | 301.367 | 42460 | 11.013 |
| `nurl.wasm.nwasm` | ok | 5 | 265.907 | 249.810 | 271.693 | 2.3101 | 265.224 | 4752 | 2.463 |
| `c.wasm.wasmtime` | ok | 5 | 225.810 | 221.533 | 235.125 | 1.9618 | 251.455 | 40920 | 5.429 |
| `c.wasm.nwasm` | ok | 5 | 254.958 | 247.773 | 261.453 | 2.2150 | 254.370 | 6400 | 2.544 |
| `rust.wasm.wasmtime` | ok | 5 | 231.242 | 229.295 | 235.522 | 2.0090 | 314.178 | 43076 | 33.174 |
| `rust.wasm.nwasm` | ok | 5 | 258.296 | 256.179 | 267.466 | 2.2440 | 258.160 | 6924 | 4.324 |

### `csv_table_pipeline`

4 parses + scans of a 100k-row RFC 4180 table. Part 6 (`amd-avx512ifma-vaes-sha-adx`). Output: `4173891341820504351`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 73.166 | 72.545 | 73.671 | 1.0215 | 73.056 | 21116 | 0.624 |
| `nurl.native.dispatch-off` | ok | 5 | 73.418 | 72.513 | 73.866 | 1.0250 | 73.298 | 21116 | 0.671 |
| `nurl.native.march-native` | ok | 5 | 72.899 | 72.223 | 74.882 | 1.0178 | 72.774 | 21116 | 0.615 |
| `c.native` | ok | 5 | 88.122 | 83.857 | 88.672 | 1.2303 | 88.033 | 24924 | 0.677 |
| `c.native.march-native` | ok | 5 | 83.083 | 80.826 | 84.195 | 1.1600 | 82.956 | 24908 | 0.669 |
| `rust.native` | ok | 5 | 71.625 | 70.864 | 73.193 | 1.0000 | 71.486 | 26536 | 0.838 |
| `rust.native.march-native` | ok | 5 | 72.044 | 71.737 | 73.442 | 1.0058 | 71.949 | 26512 | 0.842 |
| `nurl.wasm.wasmtime` | ok | 5 | 173.095 | 171.053 | 181.828 | 2.4167 | 233.754 | 65744 | 7.860 |
| `nurl.wasm.nwasm` | ok | 5 | 139.762 | 136.663 | 151.503 | 1.9513 | 139.578 | 25848 | 2.299 |
| `c.wasm.wasmtime` | ok | 5 | 149.648 | 148.135 | 155.718 | 2.0893 | 172.717 | 82700 | 5.695 |
| `c.wasm.nwasm` | ok | 5 | 130.300 | 125.711 | 137.448 | 1.8192 | 130.134 | 43144 | 1.715 |
| `rust.wasm.wasmtime` | ok | 5 | 139.748 | 136.280 | 140.710 | 1.9511 | 209.734 | 77332 | 26.203 |
| `rust.wasm.nwasm` | ok | 5 | 117.049 | 115.540 | 123.081 | 1.6342 | 116.932 | 42124 | 3.341 |

### `chacha20`

ChaCha20 over 16 MiB (RFC 8439). Part 4 (`amd-avx512ifma-vaes-sha-adx`). Output: `3720502699256473595`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 3.913 | 3.867 | 4.202 | 1.0000 | 3.836 | 1572 | 0.628 |
| `nurl.native.dispatch-off` | ok | 5 | 11.568 | 11.546 | 12.232 | 2.9564 | 11.502 | 1572 | 0.648 |
| `nurl.native.march-native` | ok | 5 | 3.957 | 3.883 | 4.547 | 1.0113 | 3.882 | 1568 | 0.586 |
| `c.native` | ok | 5 | 31.789 | 31.756 | 32.384 | 8.1242 | 31.720 | 1812 | 0.670 |
| `c.native.march-native` | ok | 5 | 26.047 | 25.881 | 26.481 | 6.6567 | 25.981 | 1868 | 0.661 |
| `rust.native` | ok | 5 | 34.711 | 34.548 | 35.880 | 8.8710 | 34.626 | 2148 | 0.803 |
| `rust.native.march-native` | ok | 5 | 28.250 | 28.172 | 29.255 | 7.2197 | 28.167 | 2232 | 0.864 |
| `nurl.wasm.wasmtime` | ok | 5 | 69.550 | 61.045 | 81.282 | 17.7748 | 103.825 | 42656 | 8.304 |
| `nurl.wasm.nwasm` | ok | 5 | 45.522 | 38.589 | 50.071 | 11.6339 | 45.403 | 4836 | 2.311 |
| `c.wasm.wasmtime` | ok | 5 | 63.399 | 60.825 | 69.831 | 16.2027 | 77.461 | 40560 | 4.590 |
| `c.wasm.nwasm` | ok | 5 | 47.377 | 46.188 | 48.079 | 12.1081 | 47.273 | 6448 | 1.549 |
| `rust.wasm.wasmtime` | ok | 5 | 67.720 | 65.699 | 80.556 | 17.3071 | 125.686 | 40480 | 25.654 |
| `rust.wasm.nwasm` | ok | 5 | 48.285 | 47.692 | 53.658 | 12.3401 | 48.113 | 6992 | 3.255 |

### `poly1305`

Poly1305 MACs over 64 MiB (RFC 8439). Part 17 (`amd-avx512ifma-vaes-sha-adx`). Output: `2498856793803813402`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 10.033 | 9.951 | 10.574 | 1.0971 | 9.957 | 1440 | 0.590 |
| `nurl.native.dispatch-off` | ok | 5 | 18.557 | 18.530 | 19.199 | 2.0293 | 18.493 | 1440 | 0.718 |
| `nurl.native.march-native` | ok | 5 | 9.144 | 9.052 | 9.560 | 1.0000 | 9.080 | 1436 | 0.586 |
| `c.native` | ok | 5 | 17.750 | 17.668 | 17.811 | 1.9411 | 17.670 | 1812 | 0.647 |
| `c.native.march-native` | ok | 5 | 18.522 | 18.234 | 18.778 | 2.0255 | 18.458 | 1836 | 0.644 |
| `rust.native` | ok | 5 | 17.916 | 17.874 | 17.949 | 1.9592 | 17.846 | 2252 | 0.802 |
| `rust.native.march-native` | ok | 5 | 17.873 | 17.765 | 17.923 | 1.9545 | 17.793 | 2260 | 0.801 |
| `nurl.wasm.wasmtime` | ok | 5 | 120.143 | 118.492 | 125.273 | 13.1383 | 151.717 | 45632 | 7.774 |
| `nurl.wasm.nwasm` | ok | 5 | 62.494 | 56.744 | 65.281 | 6.8341 | 62.364 | 4636 | 1.935 |
| `c.wasm.wasmtime` | ok | 5 | 116.821 | 114.196 | 123.756 | 12.7750 | 129.853 | 40296 | 4.496 |
| `c.wasm.nwasm` | ok | 5 | 60.883 | 53.843 | 62.474 | 6.6579 | 60.801 | 6420 | 1.839 |
| `rust.wasm.wasmtime` | ok | 5 | 140.509 | 133.460 | 146.805 | 15.3654 | 195.803 | 40588 | 25.024 |
| `rust.wasm.nwasm` | ok | 5 | 61.423 | 54.864 | 62.891 | 6.7169 | 61.302 | 6996 | 3.068 |

### `blake2b`

BLAKE2b-512 over 32 MiB (RFC 7693). Part 1 (`intel-avx512ifma-vaes-sha-adx`). Output: `8590291023788228918`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 42.824 | 42.475 | 44.603 | 1.0324 | 42.698 | 1440 | 0.652 |
| `nurl.native.dispatch-off` | ok | 5 | 43.062 | 42.575 | 44.240 | 1.0382 | 42.973 | 1440 | 0.653 |
| `nurl.native.march-native` | ok | 5 | 41.480 | 41.283 | 42.936 | 1.0000 | 41.303 | 1440 | 0.664 |
| `c.native` | ok | 5 | 59.053 | 57.156 | 63.353 | 1.4237 | 58.968 | 1820 | 0.692 |
| `c.native.march-native` | ok | 5 | 56.492 | 53.948 | 59.673 | 1.3619 | 56.337 | 1832 | 0.686 |
| `rust.native` | ok | 5 | 65.242 | 64.972 | 66.215 | 1.5729 | 64.880 | 2224 | 0.786 |
| `rust.native.march-native` | ok | 5 | 55.314 | 54.894 | 56.606 | 1.3335 | 55.182 | 2248 | 0.772 |
| `nurl.wasm.wasmtime` | ok | 5 | 98.152 | 88.330 | 102.924 | 2.3663 | 151.370 | 46224 | 10.013 |
| `nurl.wasm.nwasm` | ok | 5 | 60.539 | 58.117 | 62.148 | 1.4595 | 60.403 | 4812 | 2.371 |
| `c.wasm.wasmtime` | ok | 5 | 98.776 | 97.383 | 104.647 | 2.3813 | 121.083 | 40424 | 4.853 |
| `c.wasm.nwasm` | ok | 5 | 82.446 | 80.908 | 84.746 | 1.9876 | 82.328 | 6432 | 1.627 |
| `rust.wasm.wasmtime` | ok | 5 | 126.979 | 123.777 | 139.684 | 3.0612 | 202.092 | 40576 | 31.196 |
| `rust.wasm.nwasm` | ok | 5 | 105.788 | 104.961 | 117.839 | 2.5504 | 105.660 | 6508 | 3.450 |

### `sha512`

SHA-512 over 16 MiB (FIPS 180-4). Part 21 (`intel-avx512ifma-vaes-sha-adx`). Output: `7091519178481951668`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 30.876 | 30.632 | 31.563 | 1.0050 | 30.718 | 1564 | 0.515 |
| `nurl.native.dispatch-off` | ok | 5 | 30.722 | 30.680 | 31.815 | 1.0000 | 30.674 | 1436 | 0.450 |
| `nurl.native.march-native` | ok | 5 | 31.250 | 30.732 | 31.302 | 1.0172 | 31.159 | 1564 | 0.455 |
| `c.native` | ok | 5 | 34.172 | 33.463 | 36.076 | 1.1123 | 34.120 | 1932 | 0.477 |
| `c.native.march-native` | ok | 5 | 35.080 | 34.819 | 35.759 | 1.1419 | 35.029 | 1932 | 0.445 |
| `rust.native` | ok | 5 | 37.563 | 37.159 | 38.189 | 1.2227 | 37.502 | 2156 | 0.606 |
| `rust.native.march-native` | ok | 5 | 33.706 | 33.548 | 34.204 | 1.0971 | 33.650 | 2172 | 0.552 |
| `nurl.wasm.wasmtime` | ok | 5 | 61.417 | 58.800 | 65.327 | 1.9991 | 94.631 | 42632 | 6.622 |
| `nurl.wasm.nwasm` | ok | 5 | 47.505 | 46.944 | 52.300 | 1.5463 | 47.421 | 4800 | 1.809 |
| `c.wasm.wasmtime` | ok | 5 | 66.404 | 59.754 | 68.957 | 2.1615 | 78.180 | 40172 | 3.474 |
| `c.wasm.nwasm` | ok | 5 | 55.343 | 48.907 | 56.456 | 1.8014 | 55.275 | 6408 | 1.159 |
| `rust.wasm.wasmtime` | ok | 5 | 64.855 | 62.374 | 72.326 | 2.1110 | 114.152 | 40352 | 21.582 |
| `rust.wasm.nwasm` | ok | 5 | 48.522 | 47.130 | 55.253 | 1.5794 | 48.010 | 6516 | 2.362 |

### `x25519`

1000 chained X25519 scalar mults (RFC 7748). Part 24 (`amd-avx512ifma-vaes-sha-adx`). Output: `6127485567278337128`.

| Cell | Status | n | Wall median | Wall min | Wall max | × fastest | CPU median | Peak RSS KiB | Floor median |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `nurl.native` | ok | 5 | 27.352 | 27.316 | 28.319 | 1.0000 | 27.278 | 1448 | 0.611 |
| `nurl.native.dispatch-off` | ok | 5 | 34.857 | 34.634 | 34.932 | 1.2744 | 34.761 | 1448 | 0.585 |
| `nurl.native.march-native` | ok | 5 | 28.160 | 27.721 | 28.737 | 1.0296 | 28.015 | 1448 | 0.606 |
| `c.native` | ok | 5 | 47.305 | 46.761 | 48.634 | 1.7295 | 47.212 | 1728 | 0.642 |
| `c.native.march-native` | ok | 5 | 45.714 | 44.747 | 45.944 | 1.6713 | 45.160 | 1860 | 0.653 |
| `rust.native` | ok | 5 | 45.251 | 45.213 | 46.454 | 1.6544 | 45.175 | 2148 | 0.824 |
| `rust.native.march-native` | ok | 5 | 46.054 | 45.916 | 60.113 | 1.6838 | 45.956 | 2180 | 0.820 |
| `nurl.wasm.wasmtime` | ok | 5 | 251.918 | 244.211 | 258.327 | 9.2104 | 294.848 | 48144 | 7.877 |
| `nurl.wasm.nwasm` | ok | 5 | 135.143 | 132.031 | 139.427 | 4.9410 | 134.952 | 5680 | 1.830 |
| `c.wasm.wasmtime` | ok | 5 | 337.727 | 336.042 | 376.633 | 12.3476 | 369.433 | 52324 | 4.582 |
| `c.wasm.nwasm` | ok | 5 | 150.310 | 149.587 | 157.515 | 5.4955 | 149.734 | 14584 | 1.947 |
| `rust.wasm.wasmtime` | ok | 5 | 420.614 | 416.947 | 449.858 | 15.3780 | 495.868 | 51300 | 25.436 |
| `rust.wasm.nwasm` | ok | 5 | 153.811 | 148.489 | 156.525 | 5.6235 | 153.683 | 16844 | 2.931 |

## Compile time

Median wall ms of the whole build of each artefact (NURL native: `nurlc` + clang).

| Benchmark | `nurl.native` | `nurl.native.march-native` | `nurl.wasm` | `c.native` | `c.native.march-native` | `c.wasm` | `rust.native` | `rust.native.march-native` | `rust.wasm` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| _(floor)_ | _49.554_ | _49.044_ | _39.384_ | _19.092_ | _18.268_ | _24.743_ | _43.320_ | _43.077_ | _51.653_ |
| `lcg` | 58.334 | 57.998 | 43.940 | 23.511 | 22.335 | 25.186 | 52.661 | 50.604 | 58.664 |
| `packet_classifier` | 59.325 | 59.114 | 42.833 | 24.241 | 23.867 | 25.259 | 52.814 | 48.416 | 58.390 |
| `ring_write` | 71.942 | 72.031 | 59.156 | 26.035 | 27.080 | 25.716 | 57.277 | 58.835 | 66.803 |
| `histogram_bins` | 67.242 | 71.730 | 52.210 | 26.015 | 25.028 | 24.937 | 54.477 | 55.859 | 66.773 |
| `prefix_scan` | 68.341 | 68.113 | 55.837 | 29.867 | 31.182 | 29.827 | 59.597 | 60.823 | 74.419 |
| `binary_search` | 83.632 | 87.305 | 71.798 | 44.228 | 37.015 | 37.426 | 70.284 | 75.538 | 80.151 |
| `sort_window` | 85.085 | 86.403 | 76.735 | 36.299 | 38.705 | 35.975 | 73.318 | 74.851 | 83.606 |
| `bloom_filter` | 86.130 | 92.611 | 80.294 | 37.912 | 42.869 | 62.186 | 68.683 | 75.318 | 178.719 |
| `hash_join` | 158.682 | 146.824 | 124.278 | 60.660 | 68.544 | 32.864 | 102.852 | 111.526 | 114.713 |
| `sieve` | 67.887 | 70.117 | 52.899 | 27.934 | 29.008 | 24.335 | 65.531 | 63.986 | 70.362 |
| `fib` | 80.054 | 80.619 | 66.315 | 34.726 | 36.175 | 40.737 | 71.571 | 73.362 | 83.506 |
| `collatz` | 70.910 | 73.804 | 60.238 | 31.255 | 33.633 | 35.387 | 64.368 | 66.053 | 79.916 |
| `matmul` | 72.617 | 78.025 | 58.766 | 33.674 | 41.025 | 30.186 | 70.786 | 78.175 | 74.973 |
| `json_parse` | 297.134 | 300.237 | 227.716 | 50.300 | 50.770 | 26.489 | 138.650 | 138.983 | 121.162 |
| `nbody` | 79.591 | 83.323 | 73.486 | 38.424 | 40.404 | 25.643 | 74.165 | 71.945 | 86.723 |
| `safe_record_array` | 196.210 | 200.645 | 103.382 | 40.186 | 44.586 | 36.222 | 85.178 | 90.261 | 92.776 |
| `payload_state_machine` | 162.667 | 162.698 | 103.106 | 40.443 | 42.384 | 35.296 | 85.786 | 88.461 | 85.761 |
| `captured_closure_queue` | 221.688 | 223.868 | 111.490 | 39.374 | 40.802 | 25.986 | 103.410 | 104.573 | 100.710 |
| `dynamic_method_mix` | 271.826 | 274.270 | 166.529 | 51.926 | 55.810 | 42.301 | 121.916 | 126.203 | 126.868 |
| `csv_table_pipeline` | 505.088 | 533.977 | 443.414 | 119.759 | 132.189 | 36.640 | 225.890 | 229.342 | 221.406 |
| `chacha20` | 462.383 | 382.519 | 648.311 | 54.800 | 57.377 | 36.429 | 100.600 | 107.894 | 108.803 |
| `poly1305` | 321.404 | 302.589 | 329.567 | 57.857 | 59.154 | 34.938 | 107.304 | 110.836 | 120.669 |
| `blake2b` | 381.524 | 372.521 | 239.459 | 57.272 | 64.020 | 31.588 | 122.903 | 129.542 | 133.184 |
| `sha512` | 282.676 | 290.953 | 194.497 | 40.812 | 46.897 | 25.709 | 89.968 | 88.906 | 88.322 |
| `x25519` | 1045.309 | 946.591 | 667.575 | 446.376 | 415.338 | 36.445 | 519.270 | 507.311 | 532.013 |

## Artefact size

Bytes as built, and after removing debug information: native with `strip`, wasm with
every custom section removed. The `.debug_*` sections and custom sections present are
in the JSON (`facts`).

| Benchmark | `nurl.native` | `nurl.native.march-native` | `nurl.wasm` | `c.native` | `c.native.march-native` | `c.wasm` | `rust.native` | `rust.native.march-native` | `rust.wasm` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `lcg` | 11192 / 7800 | 11288 / 7896 | 25510 / 25510 | 6176 / 4520 | 6272 / 4616 | 951944 / 20785 | 4493016 / 337472 | 4493112 / 337568 | 2188649 / 52529 |
| `packet_classifier` | 11176 / 7784 | 11352 / 7960 | 25436 / 25436 | 6160 / 4488 | 6368 / 4696 | 951967 / 20712 | 4493400 / 337592 | 4493608 / 337800 | 2188561 / 52258 |
| `ring_write` | 11496 / 8008 | 11592 / 8104 | 25537 / 25537 | 6352 / 4656 | 6440 / 4776 | 952241 / 20784 | 4493416 / 337656 | 4493624 / 337864 | 2188602 / 52341 |
| `histogram_bins` | 11768 / 8280 | 12456 / 8968 | 25634 / 25634 | 6592 / 4896 | 7328 / 5656 | 952442 / 20867 | 4493680 / 337896 | 4494512 / 338728 | 2188706 / 52421 |
| `prefix_scan` | 11416 / 8024 | 11400 / 8008 | 25887 / 25887 | 6424 / 4760 | 6424 / 4760 | 953216 / 21146 | 4493648 / 337880 | 4493648 / 337880 | 2188961 / 52694 |
| `binary_search` | 12368 / 8912 | 12432 / 8976 | 25646 / 25646 | 6744 / 5080 | 7064 / 5400 | 952973 / 21292 | 4494312 / 338528 | 4494600 / 338816 | 2189450 / 53113 |
| `sort_window` | 11608 / 8184 | 11608 / 8184 | 25913 / 25913 | 6408 / 4744 | 6488 / 4824 | 953514 / 21244 | 4493744 / 337976 | 4493744 / 337976 | 2189059 / 52792 |
| `bloom_filter` | 11672 / 8184 | 12120 / 8632 | 25777 / 25777 | 6512 / 4816 | 7216 / 5520 | 953506 / 21008 | 4493608 / 337832 | 4493800 / 338024 | 2188820 / 52547 |
| `hash_join` | 18992 / 15472 | 15280 / 11760 | 27816 / 27816 | 8480 / 6784 | 9632 / 7936 | 960571 / 23024 | 4495792 / 340040 | 4497024 / 341272 | 2191104 / 54796 |
| `sieve` | 11752 / 8264 | 12328 / 8840 | 25575 / 25575 | 6800 / 5080 | 7232 / 5512 | 953133 / 21565 | 4492848 / 337432 | 4493472 / 338056 | 2188538 / 52371 |
| `fib` | 11152 / 7720 | 11152 / 7720 | 25397 / 25397 | 6208 / 4520 | 6208 / 4520 | 951872 / 20673 | 4492512 / 337096 | 4492512 / 337096 | 2188159 / 52076 |
| `collatz` | 11112 / 7720 | 11416 / 8024 | 25420 / 25420 | 6136 / 4472 | 6248 / 4584 | 951985 / 20697 | 4492448 / 337064 | 4492544 / 337160 | 2188174 / 52100 |
| `matmul` | 12024 / 8536 | 15736 / 12248 | 25839 / 25839 | 6984 / 5232 | 10408 / 8656 | 953716 / 21713 | 4493760 / 338160 | 4497344 / 341744 | 2189277 / 53039 |
| `json_parse` | 40632 / 33000 | 40728 / 33096 | 47357 / 47357 | 10040 / 7968 | 10024 / 7952 | 1045212 / 29912 | 4507096 / 348808 | 4507112 / 348824 | 2219684 / 77334 |
| `nbody` | 13040 / 9584 | 13056 / 9600 | 27488 / 27488 | 8112 / 6264 | 7968 / 6120 | 956085 / 22675 | 4494312 / 338936 | 4494280 / 338904 | 2189866 / 53802 |
| `safe_record_array` | 32200 / 25720 | 32712 / 26232 | 36458 / 36458 | 6872 / 5144 | 8552 / 6824 | 955691 / 21937 | 4494552 / 338512 | 4494968 / 338928 | 2190014 / 53501 |
| `payload_state_machine` | 26576 / 20856 | 26608 / 20888 | 33563 / 33563 | 7048 / 5280 | 7048 / 5280 | 957949 / 21889 | 4495168 / 339064 | 4495200 / 339096 | 2190215 / 53623 |
| `captured_closure_queue` | 37288 / 29832 | 37272 / 29816 | 39168 / 39168 | 9120 / 7088 | 9120 / 7088 | 961914 / 23455 | 4500256 / 342056 | 4500240 / 342040 | 2193350 / 55455 |
| `dynamic_method_mix` | 36328 / 28976 | 36312 / 28960 | 38070 / 38070 | 8872 / 6608 | 8920 / 6656 | 959274 / 22633 | 4498304 / 340856 | 4498304 / 340856 | 2192040 / 54687 |
| `csv_table_pipeline` | 68904 / 61056 | 70328 / 62480 | 69959 / 69959 | 17232 / 15136 | 18112 / 16016 | 988494 / 30490 | 4505072 / 348480 | 4505840 / 349248 | 2199736 / 62632 |
| `chacha20` | 45568 / 39456 | 39632 / 33296 | 39491 / 39491 | 7648 / 5928 | 8320 / 6600 | 959571 / 22480 | 4494016 / 338584 | 4494640 / 339208 | 2189790 / 53608 |
| `poly1305` | 38440 / 31872 | 37056 / 30160 | 35014 / 35014 | 7520 / 5800 | 8096 / 6376 | 957618 / 22299 | 4493824 / 338392 | 4494288 / 338856 | 2189482 / 53289 |
| `blake2b` | 39208 / 32816 | 40120 / 33728 | 43409 / 43409 | 9072 / 7256 | 9808 / 7992 | 962097 / 23846 | 4496368 / 340872 | 4496912 / 341416 | 2191842 / 55560 |
| `sha512` | 36736 / 30136 | 37344 / 30744 | 41564 / 41564 | 8368 / 6584 | 9600 / 7816 | 958613 / 23154 | 4495024 / 339536 | 4495712 / 340224 | 2190783 / 54511 |
| `x25519` | 46832 / 40816 | 46904 / 40944 | 48743 / 48743 | 40312 / 38592 | 34352 / 32664 | 1203726 / 76838 | 4527024 / 371592 | 4521376 / 365944 | 2244463 / 108355 |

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


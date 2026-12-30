# NURL benchmarks

Twenty-five benchmarks. Fifteen of them in five languages — **NURL**,
**C**, **Rust**, **Node** and **Python** — and ten in NURL, C and Rust:
five language-feature rows (`safe_record_array`, `payload_state_machine`,
`captured_closure_queue`, `dynamic_method_mix`, `csv_table_pipeline`) and
five cryptographic kernels (`chacha20`, `poly1305`, `blake2b`, `sha512`,
`x25519`). A row is timed only when all of its implementations print the same
line.

Two runners read the same roster: `bench.sh` compares languages on the
native target, and [`wasmbench.sh`](#the-wasm-suite--wasmbenchsh) compares
native against `wasm32-wasi` on two runtimes.

```sh
./build.sh                 # build/nurlc + stdlib/runtime.o must exist first
./bench/bench.sh           # the whole suite
./bench/bench.sh --quick   # one run per cell, for a smoke test
./bench/bench.sh --bench lcg --bench sieve
./bench/bench.sh --stdout  # print the report, write nothing
./bench/bench.sh --scale 100   # every benchmark does 100x the work (NURL/C/Rust)
BENCH_SCALE=100 ./bench/bench.sh   # the same, from the environment
```

`--scale N` (default `$BENCH_SCALE`, else 1) is the workload multiplier
[described under the wasm suite](#the-wasm-suite--wasmbenchsh): x1 is the
published contract, and a xN run is NURL / C / Rust only — the Node and
Python peers have no multiplier — written to `RESULTS-xN.md` and
`results/xN.json` beside the x1 report, never over it. `bench.yml` takes
the same `scale` input on a manual run; push and tag runs are always x1.

It writes two files:

| File | For | Contents |
|---|---|---|
| [`results/latest.json`](https://github.com/nurl-lang/nurl/blob/bench-data/bench/results/latest.json) | machines | Run times, compile times, checksums, host and toolchain versions. The landing page's benchmark table is generated from this file at publish time by `tools/gen-bench-table.mjs`. |
| [`RESULTS.md`](https://github.com/nurl-lang/nurl/blob/bench-data/bench/RESULTS.md) | humans | The same run rendered: run times, compile times, the correctness gate, and the process-start-up floor. |

Both are refreshed by [`.github/workflows/bench.yml`](../.github/workflows/bench.yml)
on a fixed `ubuntu-latest` runner — nightly, and on demand from the Actions
tab and for every release tag. The runs publish the files to the
`bench-data` branch, where nurl-lang.org takes its numbers from.

## One toolchain against another — `ledger.py`

[`ledger.py`](ledger.py) answers another question than the two runners: what
did a change to the compiler, the library or the runtime do, on every program
we measure? It records instructions, wall time, allocations, peak RSS and
system calls for the twenty-five programs above (native, and with `--wasm` on
packages/nwasm), the compiler compiling itself, and ten programs shaped like
real use ([`real/`](real): logs, CSV, JSON, HTTP, maps, strings, sorting), and
sets two such records side by side. [`LEDGER.md`](LEDGER.md) holds the numbers
it was written for: the baseline, the floor of every row, what each idea
gained and cost, and the ideas that did not work.

```sh
python3 bench/ledger.py run --tree . --label before --out before.json --wasm
python3 bench/ledger.py run --tree ../candidate --label after --out after.json --wasm
python3 bench/ledger.py compare before.json after.json
```

It needs `strace`, clang and [DynamoRIO](https://dynamorio.org) (for the
instruction counts: `DYNAMORIO_HOME`, or `--no-insns`), and for `--wasm` what
the wasm suite needs.

## Library work and data layouts — `additional/`

[`additional/`](additional/README.md) times the standard library's own work (JSON, compression, text to
numbers, regular expressions, images, hashes) and records in two memory layouts. It is not part of the
roster below or of CI.

## On Windows — `bench.ps1`

[`bench.ps1`](bench.ps1) is the same suite, same manifest, same protocol,
for a Windows box. It needs `build.bat` to have run, plus clang, rustc,
node and a Python the `py` launcher can find.

```powershell
build.bat --no-tests               # build\nurlc.exe + stdlib\runtime.o
pwsh bench\bench.ps1               # the whole suite
pwsh bench\bench.ps1 -Quick        # one run per cell, for a smoke test
pwsh bench\bench.ps1 -Bench lcg,sieve
pwsh bench\bench.ps1 -Stdout       # print the report, write nothing
pwsh bench\bench.ps1 -Scale 100    # x100, NURL/C/Rust (or set BENCH_SCALE)
pwsh bench\wasmbench.ps1 -Quick    # the wasm suite, see below
```

It writes `results/latest-windows.json` and `RESULTS-WINDOWS.md`, **not** the
two files above, which hold the Linux CI numbers the landing page publishes.

[`wasmbench.ps1`](wasmbench.ps1) is the matching port of `wasmbench.sh`
(below): same ten cells per row, same gate, `-Scale`, `-NwasmAllLangs`,
writing `results/wasm-latest-windows.json` and `WASMRESULTS-WINDOWS.md`. It
builds `wasmbuilder` and `nwasm` through `nurl.bat` and additionally needs
zig, `rustup target add wasm32-wasip1` and `wasmtime`. No CI job runs it, and
its Windows-only branches (the `nurl.bat` package build and the `-lwinhttp`
native link) are untested.

## The contract

Every implementation of a benchmark:

1. takes no arguments and reads no input except `data.json` where the
   benchmark says so;
2. computes a checksum and **prints exactly one line** — that value in
   decimal, masked to 63 bits so the languages without an unsigned
   64-bit type can print it too;
3. prints nothing else.

`bench.sh` runs all of a row's implementations, compares their lines,
and only then times them. A mismatch fails the run.

The `// benchmark-contract:` line at the top of each source file is the
algorithm's parameters in one line — seed, iteration count, constants —
so the files can be checked against each other by reading, not just by
running.

## The roster

Defined in [`manifest.tsv`](manifest.tsv), which is what both `bench.sh`
and `perfstat.sh` read.

| Benchmark | Shape |
|---|---|
| `lcg` | Loop-carried mul/add/shift/xor dependency the unroller cannot compose |
| `packet_classifier` | A data-dependent 50/50 branch the predictor cannot learn |
| `ring_write` | Dependent store per iteration plus address computation |
| `histogram_bins` | Read-modify-write at a data-dependent index |
| `prefix_scan` | Store-bound fill, then a serial load/add dependency chain |
| `binary_search` | Pointer-chasing: each load address depends on the last compare |
| `sort_window` | Branchless compare/exchange mill over a 64-byte window |
| `bloom_filter` | Four unpredictable loads per query over a 2 KB working set |
| `hash_join` | Cheap Bloom early-out plus a rare, branchy join path |
| `sieve` | Irregular-stride byte writes, then one linear scan |
| `fib` | The call/return path: ~15M calls after LLVM turns one recursion into a loop |
| `collatz` | Control-flow-heavy inner loop with no array at all |
| `matmul` | Triple-nested loop, flat indexing, column-strided reads |
| `json_parse` | Allocator pressure, string handling, recursive descent |
| `nbody` | IEEE-754 doubles: sqrt and divide throughput, the FPU rather than the ALU |
| `safe_record_array` | By-value records in and out of a bounds-checked Vec: aggregate layout, pass/return, moves |
| `payload_state_machine` | Payload-bearing enum, option and result matches; an owned String on the error exit |
| `captured_closure_queue` | Indirect calls through closures of five capture shapes, the queue refilled as it runs |
| `dynamic_method_mix` | Trait-object dispatch: a vtable load and two indirect calls per step |
| `csv_table_pipeline` | The stdlib CSVTable hot path: quote-aware parse, cell index, zero-copy views |
| `chacha20` | 32-bit add/rotate/xor rounds; NURL calls stdlib `chacha20_xor` (v128 / v256 lanes) |
| `poly1305` | Serial 64x64→128 multiply/carry chain through the accumulator, radix 2^64 |
| `blake2b` | 64-bit add/xor/rotate G mixes with SIGMA-permuted message gathers |
| `sha512` | 80-round 64-bit serial compression chain plus the message schedule |
| `x25519` | Montgomery ladder over GF(2^255−19): radix-2^51 128-bit field multiplies |

No two rows measure the same shape.

### The language-feature rows

The fifteen five-language rows are kernels over integers and doubles;
none of them holds a record, matches a sum type, calls through a pointer
or parses text into a structure. The five rows after `nbody` each measure
one of those mechanisms, in **safe** NURL (no `unsafe`, no raw pointer),
where the kernels above use raw blocks:

| Row | Dimension it adds | Nearest existing row |
|---|---|---|
| `safe_record_array` | A `Vec` of 4096 four-field records: two records read **by value**, passed to a function that returns a two-field record by value, a record returned by value and stored back, half the steps an exchange of two whole records — all through the bounds-checked `vec_at` / `vec_put` | `nbody` (records, but an `unsafe` struct-of-arrays) |
| `payload_state_machine` | Events decoded into a payload-bearing enum, matched by a step that returns `!St Fault` (an option lookup inside); on the error exit (1 event in 68) the fault carries an **owned String** the handler reads and drops | `collatz` (branchy control flow, but no data in the branches) |
| `captured_closure_queue` | A queue of 16 `( @ u64 u64 )` closures made by five constructors whose environments differ (one, two or three u64s, a captured `Vec`, a record); an input-chosen one called per step, every 256th step a fresh closure replacing one | `fib` (a direct call; nothing else calls through a pointer) |
| `dynamic_method_mix` | 64 `%Op` trait objects of four struct types (one owns a `Vec`), types and call order both input-chosen; a vtable load and two indirect calls (`apply`, `weight`) per step | `captured_closure_queue` (one pointer beside its environment, not a table of them) |
| `csv_table_pipeline` | The stdlib's own `CSVTable` (stdlib/ext/csv.nu) end to end: a 100k-row, 4.29 MB RFC 4180 document with quoted fields, `""` escapes and an embedded line break, copied and parsed four times, then five columns read per row through zero-copy `csv_table_view`s and aggregated per city | `json_parse` (the other stdlib parser, and the other allocating row) |

All five draw their input from the MMIX LCG `lcg` uses (`x >> 33` as the
draw), so every index, callee and branch is data-dependent, and fold
their state into a 64-bit FNV-style checksum. `BENCH_SCALE` multiplies
the step count (the pass count for `csv_table_pipeline`).

C and Rust carry the same algorithm, sizes and semantics; where a
language has no such construct, the peer spells out what the others
lower to, and the header says so:

* **C has no closures, sum types or trait objects.** Its closures are
  `{ function pointer, malloc'd environment }` pairs, its trait objects
  `{ data pointer, vtable pointer }` pairs over a static table of
  function pointers, its enum, option and result tagged structs, and its
  fault message a malloc'd buffer. Rust uses `Box<dyn Fn(u64) -> u64>`,
  `Box<dyn Op>`, enums, `Option`, `Result` and `String`.
* **C does not bounds-check.** `safe_record_array` is the row where that
  shows: its C column is the unchecked floor the two checked languages
  are measured against (Rust's checked indexing lands on it).
* **Inlining is allowed everywhere.** No language is told not to inline
  `mix` / `bump` or the step function, so after optimisation those rows
  measure the record and payload traffic, not a call sequence. The
  indirect calls in the closure and trait-object rows cannot be inlined
  — that is their point.
* **CSV: neither C nor Rust has a CSV reader in its standard library**
  (and this suite builds with bare `rustc`, no crates), so both carry the
  CSVTable layout by hand: one content buffer, an (offset, length) pair
  per cell with a negative offset into a separate buffer for cells with
  `""` escapes, a row-start / row-length index, the header row kept
  apart, the same quote, separator and end-of-row rules as
  `__csv_parse_content`, and a view accessor that bounds-checks
  (row, column). The one difference of method: they scan an unquoted
  cell byte by byte, the stdlib 16 bytes at a time (`nurl_scan_byte3`,
  SSE2).

### The crypto rows

The last five rows test **the standard library**, not a hand-written
kernel: each `.nu` file is a short driver around the stdlib's own
implementation — `chacha20_xor` and `poly1305_mac`
(stdlib/std/chacha20poly1305.nu), `blake2b512_pure`
(stdlib/std/hash_blake2b.nu), `sha512_pure` (stdlib/std/hash_sha512.nu)
and `x25519` (stdlib/std/x25519.nu) — because that code is what a NURL
program doing TLS, Noise or age runs. C and Rust have none of the
five in their standard libraries, so their files carry the algorithm
written out by hand, line for line the same in both, and in the
formulation the stdlib uses for Poly1305 — radix 2^64, four 64x64→128
products a block, as OpenSSL's and BoringSSL's scalar code has it. For
X25519 they carry the TweetNaCl ladder over the donna-c64 field (radix
2^51) and the ref10 inversion chain, with native 128-bit products, where the
stdlib uses four 64-bit words (ADX blocks where present) and a divstep
inverse. ChaCha20 differs too: the stdlib runs it on `v128` lanes
(`v256` lanes in its x86-64-v3 clone), C and Rust carry the scalar RFC
rounds (the stdlib's own big-endian fallback), and that gap is what the
row shows.

Every workload is chained — a digest feeds the next message, a tag the
next key, an X25519 result the next scalar — so nothing can be hoisted,
and every source names its RFC/FIPS test vector. `x25519` is RFC 7748
§5.2's iteration test, so its x1 output is the RFC's own 1000-iteration
value. Node and Python are `n/a` on these rows (manifest column 4): a JS
or Python port of a 64-bit cipher would measure BigInt, not the language.

`nbody` is the one row not defined over integers: its critical path runs
through the FPU's long-latency, non-pipelined sqrt and divide units.

### How the languages are held to the same algorithm

Nine of the fifteen five-language rows are defined over 64-bit unsigned
integers, which two of the five languages do not have:

* **Python** has arbitrary-precision integers, so every step masks
  explicitly. Always exact, and slow — that is the measurement.
* **JavaScript** has no 64-bit integer at all. Where the algorithm
  genuinely needs 64 bits (`lcg`, `bloom_filter`, `hash_join`) the port
  uses `BigInt`; where 32 bits suffice it uses
  Numbers with `Math.imul`, which is exactly defined as the wrapping
  32-bit multiply. Each file states which and why in its header.

The rule is *each language at its fastest exact representation*, and the
checksum gate is what keeps "fastest" from drifting into "different".

`nbody` is defined over IEEE-754 doubles, JavaScript's own numeric type, and
`Math.sqrt` is the same correctly rounded hardware instruction the compiled
back ends emit, so Node runs the identical arithmetic there with no
representation cost.

For bit-exactness across five languages `nbody` keeps three rules:

* **No `-ffast-math`, and no multiply-add contraction.** JS and Python
  cannot fuse `dx*dx + dy*dy` into an fma and would disagree in the last
  bits. The baseline `x86-64` target has no FMA instruction; a build with a
  `-march=` flag needs `-ffp-contract=off` for this row.
* **The same operation order in all five files.** IEEE addition is not
  associative, so a reordered sum is a different number.
* **The same data layout in all five files**: struct-of-arrays, the layout
  that is natural in all five. An array-of-structs port in one language would
  put the layout's cost in the row.

What is left is IEEE-754 exact by specification — `+`, `-`, `*`, `/` and
`sqrt` are all correctly rounded — so five conforming implementations
evaluating the same expressions in the same order must agree to the bit.
The row prints the bit pattern of the final energy.

## What is **not** in the timing suite

* `brackets`, `csv_sum`, `histogram`, `quicksort`, `rot13` and `words`
  are the held-out corpus for the generation-accuracy study in
  [`genacc/`](genacc/) and the token study in
  [`TOKEN_EFFICIENCY.md`](TOKEN_EFFICIENCY.md). Their workloads are a
  single short string: they measure process start-up, not a language.
  [`verify.sh`](verify.sh) is their cross-language correctness gate.

  `genacc/` is self-contained: each task's prompt *and* its expected
  output are pinned in [`genacc/tasks.json`](genacc/tasks.json), and the
  scorer never reads the files here. So a benchmark that appears in both
  places can hold a different workload in each — `matmul` is 256×256 in
  the timing suite and 128×128 in the genacc task.
* `http_server.{nu,js}` + `rust_http_server/` are the HTTP-server peer
  benchmark, driven by [`run_http.sh`](run_http.sh) with `oha` as the
  load generator; results in [`HTTP_RESULTS.md`](https://github.com/nurl-lang/nurl/blob/bench-data/bench/HTTP_RESULTS.md). It
  measures requests per second, not wall clock, so it has its own runner.
  `run_http.sh --suite db` runs the same two servers' database endpoints
  — TechEmpower's `/json` `/db` `/queries` `/fortunes` `/updates` and
  HttpArena's `/async-db`, over [`http_db_schema.sql`](http_db_schema.sql)
  — NURL (packages/psql) against Rust (tokio-postgres), with a throwaway
  PostgreSQL pinned to cores of its own unless `DATABASE_URL` names one;
  results in [`HTTP_DB_RESULTS.md`](https://github.com/nurl-lang/nurl/blob/bench-data/bench/HTTP_DB_RESULTS.md). Both write their
  JSON bodies value by value with no tree in between (json.nu's streaming
  writer; serde's derive) and take text columns from the row without a
  copy; `/async-db`'s jsonb `tags` go through a parsed value on both
  sides (`Json`; `serde_json::Value`).
* `pq_compare.nu` + `rust_pq/` are the post-quantum crypto peer
  benchmark (ML-KEM, ML-DSA, SLH-DSA, SHAKE128 — pure-NURL stdlib vs
  pure-Rust RustCrypto), driven by [`run_pq.sh`](run_pq.sh); results in
  [`PQ_RESULTS.md`](https://github.com/nurl-lang/nurl/blob/bench-data/bench/PQ_RESULTS.md). `pq.nu` is the NURL-only variant of
  the same measurements with the scheme authors' reference-C and AVX2
  numbers recorded in its header.
* `tls_bench/` is the TLS peer benchmark — handshakes (full, resumed,
  per group and certificate, with server CPU split into crypto and the
  rest), the record layer, bulk throughput and the client side, NURL
  against rustls / aws-lc-rs, hyper and reqwest — driven by
  [`tls_bench/run_tls.sh`](tls_bench/run_tls.sh); results in
  [`tls_bench/TLS_RESULTS.md`](https://github.com/nurl-lang/nurl/blob/bench-data/bench/tls_bench/TLS_RESULTS.md) — an index of
  one report per CPU family of the runner pool, each led by a worst-first
  focus list. See [`tls_bench/README.md`](tls_bench/README.md).
* `stdlib_hotpath.nu` is a NURL-only profiling probe with no peers.

## The wasm suite — `wasmbench.sh`

[`wasmbench.sh`](wasmbench.sh) uses the same corpus. It asks what **targeting wasm** costs, and what running that
wasm on **NURL's own runtime** costs:

```sh
./bench/wasmbench.sh                 # the whole suite
./bench/wasmbench.sh --nwasm-all-langs  # + C/Rust on nwasm
./bench/wasmbench.sh --quick --bench lcg
./bench/wasmbench.sh --scale 100     # every benchmark does 100x the work
```

`--scale N` (default `$BENCH_SCALE`, else 1) multiplies every
benchmark's workload before it is compiled.
Each NURL, C and Rust source defines its multiplier once — `: u64
BENCH_SCALE 1`, `#define BENCH_SCALE 1ULL`, `const BENCH_SCALE: u64 = 1;`
— and multiplies its iteration count by it (`lcg` 20M → 2G steps at x100),
or repeats its kernel that many times where a bigger problem would change
the program's memory behaviour: `fib` sums N calls of `fib(35)`, `sieve`
re-sieves the same 10 MB, `matmul` multiplies N differently-seeded pairs.
The script rewrites that one number in a copy of each source, so a xN
program is the same program with a bigger constant, and it refuses to run
if any source has no such line. A large N amortises process start-up and the
runtimes' module compilation, which at x1 are a large share of a 40 ms
cell, and leaves the generated code; a xN run writes `WASMRESULTS-xN.md`
and `results/wasm-xN.json` beside the x1 report rather than replacing it.
`bench.sh` takes the same `--scale` (and `BENCH_SCALE`); the Python and
JavaScript peers have no multiplier, so a scaled `bench.sh` run is NURL /
C / Rust only.

Running the C and Rust modules on `nwasm` too is opt-in, because the `nwasm`
cells take most of the time.

Each benchmark's NURL, C and Rust sources are compiled **twice** — native
and `wasm32-wasi` — and each module is run on **two** runtimes: the
external reference `wasmtime` (Cranelift JIT) and
[`packages/nwasm`](../packages/nwasm), a WebAssembly runtime written in
pure NURL. Ten timed cells per row, all gated on printing the
same line as the native NURL binary. Results: [`WASMRESULTS.md`](https://github.com/nurl-lang/nurl/blob/bench-data/bench/WASMRESULTS.md) and
[`results/wasm-latest.json`](https://github.com/nurl-lang/nurl/blob/bench-data/bench/results/wasm-latest.json).

The tenth cell is the NURL module linked with `--no-gc-sections`
([`packages/wasmbuilder`](../packages/wasmbuilder/README.md#--gc-sections-is-the-default-and---no-gc-sections-the-escape-hatch)).

C and Rust are the control: without them a wasm-vs-native ratio cannot
distinguish "wasm is slower here" from "NURL's wasm pipeline is slower
here".

The pieces are all built from this repo rather than from an installed
toolchain — `nurlc`, `stdlib/runtime.o`,
[`packages/wasmbuilder`](../packages/wasmbuilder) (NURL → wasm) and
`packages/nwasm` (the runtime) — so the numbers describe this working
tree. What it additionally needs on the host is `zig` (wasi-libc +
`wasm-ld`, and the NURL toolchain bundles one), `rustup target add
wasm32-wasip1`, and the external reference `wasmtime`, which is
not vendored here.

`$WASMTIME` points at that reference binary; left unset, the script takes
whatever `wasmtime` resolves to on `PATH`. The report's environment table
names both runtimes.

[`.github/workflows/wasm-bench.yml`](../.github/workflows/wasm-bench.yml)
runs all of the above on a fixed `ubuntu-latest` runner and publishes the
refreshed report to the `bench-data` branch, the same way `bench.yml` does
for `RESULTS.md`. It is
manual-only (Actions tab, as with `http-bench` and `pq-bench`).
Its `quick` input smoke-tests the harness at one repetition per cell and
publishes nothing; its `scale` input runs the suite at xN and publishes
`WASMRESULTS-xN.md` beside the x1 report.

## Two builds of the runtime — `nwasm_ab.py`

[`nwasm_ab.py`](nwasm_ab.py) runs several builds of `packages/nwasm`, and
wasmtime, on the suite's wasm modules, interleaved on one host, and prints
the least CPU time of each cell beside its ratio to the first engine's.

```bash
python3 bench/nwasm_ab.py --engine base=/tmp/nwasm-main --engine new=/tmp/nwasm --wasmtime
python3 bench/nwasm_ab.py --engine t8=/tmp/nwasm --engine t7=NURL_NWASM_RJIT=0:/tmp/nwasm --rows sieve,fib
```

A code generator's change can gain on one CPU family and lose on another: a
value that is stored and read back costs seven or eight cycles on AMD's Zen 3
to 5 and next to nothing on a Sapphire Rapids. The `nwasm` workflow therefore
measures on GitHub's own runners when it is started by hand with
`compare_with` set to a branch: the two builds and wasmtime, one table for each
runner it was given, with the runner's CPU above it.

## Beyond wall clock

[`perfstat.sh`](perfstat.sh) builds the NURL binaries and reports
**retired instructions and core cycles** from the CPU's own counters:

```sh
./bench/perfstat.sh --save ref.tsv     # record a baseline
./bench/perfstat.sh --against ref.tsv  # compare after a compiler change
```

Wall clock has several per cent of run-to-run drift, so anything under
~10 % there is noise. Instructions are essentially deterministic for
these single-threaded kernels and cycles do not move with the frequency
governor, which makes a 1 % regression visible. Use `bench.sh` to compare
languages, `perfstat.sh` to compare two versions of NURL.

## Physical floors — `chaincheck.sh`

A serial-chain row must not run faster than its dependency chain's
hardware minimum: `lcg`'s step is `imul(3)+add(1)+shr(1)+xor(1)` = 6
cycles, so 20M iterations cannot legitimately finish under 120M cycles.
`./bench/chaincheck.sh` builds the NURL, C and Rust binaries the way
`bench.sh` does and verifies every chain row against its documented
floor — with exact PMU cycle counts where `perf` works (a healthy row
sits within ~10 % of its floor), and as a wall-clock lower
bound at 6 GHz on PMU-less CI runners. The bench workflow runs it after
every suite run: a table with an impossible number in it fails the run
instead of getting published.

The xorshift mix in `lcg`, `ring_write` and `histogram_bins` is what keeps the
chain real: LLVM composes k affine steps into one (`x·aᵏ + cₖ`), and the row
would then measure that factor.

## Reading the numbers

* Compare a cell against the **floor row** in `RESULTS.md` (an empty
  program in the same language). A cell near the floor is process
  start-up, not the benchmark.
* All three compiled back ends are LLVM-based and all three are allowed
  to be clever — LLVM will fold an affine recurrence or pick a different
  unroll factor per language. A cell measures optimised throughput of the
  same algorithm, not the source-level iteration count.
* Absolute numbers are machine-specific. Compare deltas between runs on
  the same machine or the same CI runner spec; the committed results
  file always records which host produced it.

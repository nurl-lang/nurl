# tools/fuzz — fuzzing for nurlc and the stdlib

[`.github/workflows/fuzz.yml`](../../.github/workflows/fuzz.yml) runs the
fuzzers weekly, each time from new seeds, and on demand. A finding fails the
run and uploads its reproducer inputs from `failures/` as an artifact. After
every run the workflow renders
[`FUZZRESULTS.md`](https://github.com/nurl-lang/nurl/blob/bench-data/FUZZRESULTS.md)
with `report.py` and publishes it to the `bench-data` branch. The log of real
bugs is [`FINDINGS.json`](FINDINGS.json).

| Tool | What it does | Where it runs |
|---|---|---|
| `fuzz.sh` + `gen.py` (`FUZZ_GEN=int`) | [differential fuzzer](#differential-fuzzer--how-it-works): integer and float expressions | weekly |
| `fuzz.sh` + `genprog.py` (`FUZZ_GEN=struct`) | [differential fuzzer](#structural-programs-genprogpy): whole programs | weekly |
| `fuzz.sh` + `genreject.py` (`FUZZ_GEN=reject`) | [inverse oracle](#inverse-oracle-genrejectpy): programs that must be refused | weekly |
| `fuzz_parsers.sh` + `fuzz_parsers.py` + `parse_harness.nu` | [parser fuzzer](#parser-fuzzer--targets-inputs-triage): untrusted bytes | weekly; a short run in CI's ASan/UBSan job |
| `libdiff.py` + `libdiff.nu` | [the library against other implementations](#the-library-against-other-implementations-libdiffpy) | weekly; a part in CI's ASan/UBSan job |
| `faults.sh` + `faults.c` | [fault injection](#fault-injection-faultssh) into system calls | weekly; a part in CI |
| `typematrix.py` | [type matrix](#type-matrix-typematrixpy): every construct with every type | weekly; one shard in CI |
| `lend_forms.py` | [lend forms](#lend-forms-lend_formspy): every way to borrow, every way to take on | CI |
| `split_owner.py` | [split owners](#split-owners-split_ownerpy): a struct that several names own field by field, handed on | CI |
| `own_parts.py` | [own parts](#whose-is-a-part-own_partspy): a part a value was given or is asked for | nightly |
| `ownmatrix.py` | [ownership matrix](#ownership-matrix-ownmatrixpy): who owns a value, against another compiler | [nightly](../../.github/workflows/ownmatrix.yml); a sample in CI |
| `clofuzz.py` | [closures in closures](#closures-in-closures-clofuzzpy): what they do when they run and when they are released, against another compiler | a sample in CI; more by hand before a release |
| `partfuzz.py` | [views in parts of structs](#views-in-the-parts-of-structs-partfuzzpy): which value a view is of, once functions have moved it about | a sample in CI |
| `containers.py` | [what leaves a container](#what-leaves-a-container-containerspy): each way an element leaves one of the library's containers | CI |
| `owndiff.py` | [two compilers over ownership](#two-compilers-over-ownership-owndiffpy): do they refuse the same programs | by hand, for a change that means to change no verdict |
| `holes/check.sh`, `holes/open_check.sh` | soundness probes, and the [holes known open](holes/open/README.md) | CI |
| `mutate_delete.py` | [token deletion](#token-deletion-mutate_deletepy): the compiler must answer | by hand |
| `probe_forms.py` | asks of a list of hand-written sources: does nurlc refuse it, does clang accept its IR | by hand |
| `leak_triage.py` | groups the leaks of a sanitized corpus run by allocation site | by hand |
| `reduce.py` | [shrinks a finding](#reducing-a-finding-reducepy) | called by `fuzz.sh` |

The generators are deterministic per seed, so a finding reproduces. Seed
corpora are in the tree: the generators themselves, `fuzz_parsers.py`'s
`TEXT_SEEDS`/`BINARY_SEEDS` and its protocol generators, and `corpus/`.

## Settings of `fuzz.sh`

How to run it: [Usage](#usage).

| Variable of `fuzz.sh` | Effect |
|---|---|
| `FUZZ_GEN` | `int` (default), `struct` or `reject` |
| `FUZZ_SAN_EVERY=N` | also build every Nth seed with ASan, LSan and UBSan: a leak or a use after free in the generated ownership traffic is a finding even when stdout matches |
| `FUZZ_WASM_EVERY=N` | also compile every Nth seed to wasm32-wasi (`packages/wasmbuilder`) and run it under wasmtime, a third execution environment against the same oracle. Needs zig and wasmtime |
| `FUZZ_REDUCE=0`, `FUZZ_REDUCE_TESTS` | no reduction; the reducer's budget per finding |
| `FUZZ_RUN_TIMEOUT` | seconds one program may run (default 40) |

## What `gen.py` covers

- Integer expression trees: `+ - * / % & | ^^ << >>` and `# T` width casts.
- Float arithmetic: `# i64 OP # f a # f b` (fadd/fsub/fmul/fdiv) over
  bounded int-derived doubles, truncated back to i64 — exact f64 oracle.
- Structs: declare a struct of random-typed fields, construct an instance
  (field initialisers of a different type → field store coercion), and read
  each field back — probes `gen_member` field-load + `gen_agg_lit`
  field-store signedness.
- `let` bindings with a declared type that may differ from the initialiser
  (store coercion via `coerce_store_val`), plus variable reuse (binding
  reload signedness).
- Comparison operators (`== != < <= > >=`) — signed-vs-unsigned `icmp`.
- `int → float → int` round-trips (`# i64 # f # T v` / `# f32`) over
  exactly-representable values — probes `uitofp`/`sitofp`, `fptosi`, and
  side-channel cleanliness across the float conversion, all without needing
  to print a float bit-exactly.

The hazard behind most of this list: **the LLVM integer type cannot carry
NURL's signedness**, so the compiler carries it beside the value, and any path
that forgets to set or clear it miscompiles. Every new path that loads,
stores, casts or converts an integer must keep it.

## Structural programs (`genprog.py`)

Whole programs, with the same script as the statement-level oracle: enums with
mixed payloads, match with guards, literal constraints and or-patterns, struct
field writes, nested aggregates, generic functions and structs instantiated at
every sized type and at a concrete struct whose name looks like a type
parameter, `?T` and `!T E` with `\` propagation, traits with a required
method, a default method and a bounded generic, closures, while and foreach
loops with `break` and `continue`, `;` defer, `% Drop` destructors across
scope shapes and inside a container a struct holds, string, Vec and slice
ownership including containers of structs, helper calls and self-recursion.

Not covered: trait-object (`dyn`) dispatch, and threads or `Arc` traffic.

## Inverse oracle (`genreject.py`)

The differential fuzzers emit valid programs and ask whether the answer is
right. This one emits programs that are **ownership violations by
construction** and asks whether they are caught: a missed rejection compiles,
runs, and corrupts the heap.

A small set of violation cores (alias double free, one binding freed twice,
use after move, `String` double free, loop-carried free, iterator
invalidation) is crossed with every context the language offers (`?` arms,
`~` loops, foreach bodies, bare blocks, `;` defers, `??` arms, helpers,
generic bodies, trait methods, closure bodies) and nested.

The oracle is a diagnostic **marker**: the compile must fail *and* the message
must be the one that violation deserves, so a syntax error in the generator
cannot pass for a working checker.

## Lend forms (`lend_forms.py`)

Every way a
value comes to be borrowed (an element, a payload, a field, a parameter, what a
call or a join lends, each also under a name that hides its owner's) by every
way one is taken on (stored in a binding that outlives the owner, handed back,
put in a literal, given to a `sink`, captured), for five kinds of value. Each
combination must run clean under the sanitizers, with its owner still holding its
value or, where the value was taken out of a slot, that slot empty; or it must be
refused and listed in `lend_forms.refused`. A form that is neither yet is
listed there as `open`, with its task and the faults it is known for: it passes
with those and with no other (one with `aborted` among them ended its run at the
fault, so its leaks are not known). `--only REGEX` runs some of it, and `--keep DIR` keeps
the programs.

## Split owners (`split_owner.py`)

After `: ~ E x g  = . x under ( mk )` the new field is `x`'s and the others are
still `g`'s. Each way `x` can come to view a value, by each choice of fields that are
given a new value, on every run or some, by everything that can take the value on,
through `x` or through a further name of it, in a function and in a closure: 9936
forms. Each has to run clean under the sanitizers and print the texts it prints
where `x` owns its value to begin with, or be refused and listed in the script.
`--only REGEX` runs some of it, and `--keep DIR` keeps the programs.

## Token deletion (`mutate_delete.py`)

Takes programs that compile, blanks one token at a time, and requires the
compiler to answer each mutant: reject the file, or emit the `main` the source
still declares. A clean exit whose module has lost `main` means the construct
3d. **Altered programs** (`alter.py`) — a small program of `compiler/tests`,
   `examples` or `holes` with one slip at a random word: a word for another
   of the same program, one put in, left out, written twice, swapped with
   its neighbour, or the end of the file. Judged as the type matrix is: what
   nurlc accepts, LLVM accepts; what it refuses has a position, the source
   line and a caret, in NURL's spelling. It finds what no list of constructs
   has: a type's name called like a function, two things of one name, a
   block that returns where a value stands.

   ```bash
   python3 tools/fuzz/alter.py --n 60000 --seed 7 --backend
   ```

   About 100 programs a second on 4 cores. The seed makes a run again; a
   finding's program is in `--out`.

under the deleted token swallowed it; a timeout means the parser spun.

```bash
python3 tools/fuzz/mutate_delete.py --files 40
```

The harness copies the corpus out of the tree and runs against a private copy
of `build/nurlc`, so a concurrent `./build.sh` cannot replace the binary
underneath it.

## Type matrix (`typematrix.py`)

Every construct with a value of every type in every one of its places. What
nurlc accepts, LLVM must accept. What it refuses must have a position, the
source line and a caret, and none of the compiler's own spellings (`i8*`,
`%r4`). With `--cures` the code of the error's "Write '…'" is put in the
value's place, and the program must compile. `--shard K/N` runs a part and
`--only REGEX` one construct.

```bash
python3 tools/fuzz/typematrix.py --cures --shard 1/23 --out /tmp/matrix
```

A new construct is a line in `ONE` (one place), `DECLARED` (a place of a
declared type), `TWO` (two places) or `OWN` (a value in uses of its own type);
a new type is a line in `TYPES`.

## Parser fuzzer — targets, inputs, triage

Every file under `stdlib/` is trusted by path and uses raw memory freely,
so the code that parses bytes somebody else chose is where a memory-safe
program can still have a memory bug. Those are the targets
(`parse_harness <target> <file>...`):

| target | what reads the input | how it gets there |
|---|---|---|
| `x509` `csr` `pem` | x509_parse; csr_parse + csr_verify; pem_to_der / csr_from_pem | bytes / text |
| `cbor` `msgpack` `json` `yaml` `xml` `toml` | the decoders | bytes / text |
| `hpack` | hpack_decode_block, twice against one dynamic table (byte 0 sets its size) | bytes |
| `h2frame` | h2_parse_frame + DATA/HEADERS padding strip | bytes |
| `qpack` | qpack_decode_section, encoder- and decoder-stream instructions | bytes |
| `h3frame` | h3_frame_peek walk, SETTINGS, HEADERS → QPACK | bytes |
| `multipart` | parse_multipart_form (first line = boundary) | bytes |
| `urlish` | url_parse, url_query_decode, percent / form / query decoders, cookie_parse, ws_deflate_parse_extensions, the SSE frame parser | text |
| `tlscert` | tls_chain_verify + tls_leaf_cert on a Certificate message (byte 0 bit 0 = TLS 1.2 layout) | bytes |
| `http1` | the HTTP server's connection loop: request line, headers, Content-Length / chunked bodies, pipelining | loopback, client side |
| `h2` | the same server on the HTTP/2 prior-knowledge path: preface sniff, frames, HPACK, CONTINUATION, flow control | loopback, client side |
| `tls` | a pure-TLS listener's accept (records, ClientHello + extensions) and the server behind it | loopback, client side |
| `tlscli` | the pure-TLS client handshake (ServerHello / HRR, records) | loopback, server side |
| `ws` | WebSocket frame + message reader; byte 0 bit 0 = permessage-deflate, bit 1 = client side | loopback |
| `http1resp` | the HTTP client: status line, headers, chunked / Content-Length / to-EOF bodies | loopback, server side |
| `mqtt` | the MQTT client's packet reader, PUBLISH and property decoder | loopback, server side |

The loopback targets run the real code path: one listener per harness run,
one connection per input; a thread plays the peer, writes the input,
half-closes and drains whatever comes back. Several inputs go to one
harness run (amortising start-up, the listener and the TLS identity); a
failing batch is re-run an input at a time to name the culprit, and saved
whole (`*_batch/`) if only the batch reproduces.

Inputs per target are a mix of (a) the static seeds, (b) real captures in
`corpus/` — TLS ClientHellos from OpenSSL 3, Python `ssl` and the NURL
client (with its ML-KEM share), a server flight, OpenSSL-minted EC / RSA /
Ed25519 certificates and CSRs — and (c) a per-protocol generator that
builds a *consistent* message stream (frame and record lengths, varints,
HPACK/QPACK integers, TLS vectors, DER lengths) with adversarial field
values: fragmented records, CONTINUATION splits, padding longer than the
frame, size updates in the wrong place, duplicate extensions, overlong
integers, deflate bombs, 64-bit WebSocket lengths, 5-byte MQTT varints,
chunk sizes past 2^64. DER inputs are mutated structure-aware: one TLV node
changes and every enclosing length is recomputed, so the mutation reaches
the field parsers rather than the outermost length check. Everything then
goes through 0–6 byte-level mutations.

Allocation is capped (`--max-alloc-mb`, default 1024: an attacker-chosen
length reaching the allocator is a finding) and so is RSS (`--rss-mb`).
`--iters N` spreads N inputs over the targets; `--minutes M` gives each
target M minutes (`--jobs J` side by side) — the weekly job runs the data
formats by count and the network targets by time. To reproduce a finding:

```bash
NURL_SAN=1 ./nurl.sh -O1 tools/fuzz/parse_harness.nu /tmp/h
/tmp/h http1resp tools/fuzz/failures/parse_http1resp_seed1_it2504.bin
```

## Reducing a finding (`reduce.py`)

A seed is 150–400 lines across a dozen features. `fuzz.sh` shrinks every
finding before filing it: alongside `failures/struct_seed_N.nu` you get
`failures/struct_seed_N.min.nu`, typically a few dozen lines.

Reduction is ddmin over **statements** (brace-balanced groups, so a five-line
`??` block is one deletable item) and then over lines, repeated until a whole
sweep changes nothing.

The property must survive line deletion or the reducer converges on a
different bug, so it is fingerprinted from the *original* failure — the
normalised error message, the ASan report kind, or the specific expectation
that disagreed — and every candidate must reproduce **that**.

| mode | property | used for |
|---|---|---|
| `build` | fails to compile with the same error | build failures (the largest class) |
| `crash` | compiles, exits with the same nonzero status | runtime aborts |
| `diverge` | `-O0` and `-O2` disagree with each other | opt-sensitive miscompiles; needs no oracle |
| `check` | the self-checking program reports the same failed expectation | oracle mismatches, including *wrong at every opt level* |
| `sanitize` | same ASan/LSan/UBSan report under `NURL_SAN=1` | leaks, UAF, double free |

`check` is why `genprog.py --selfcheck` exists. It emits the same program with
each expected value embedded next to the expression that produces it, so the
program is its own oracle and exits nonzero on a mismatch. Deleting a line
then cannot desynchronise the checks that remain, as it would with the
external oracle file.

```bash
python3 tools/fuzz/genprog.py 684 --selfcheck > bug.nu
tools/fuzz/reduce.py bug.nu --mode check -o bug.min.nu
```

`--max-tests` bounds the compile budget (default 400); it then stops with
what it has.
`FUZZ_REDUCE=0` turns reduction off, `FUZZ_REDUCE_TESTS` sets the budget. The
wasm leg is not reduced — its property needs wasmbuilder and wasmtime in the
loop — so those findings keep the full program only.

## Differential fuzzer — how it works

`gen.py` builds a random **integer expression tree** over NURL's sized
types (`i8 i16 i32 i64 u u16 u32 u64`) and operators (`+ - * / % & | ^^ << >>`
and width casts `# T`). It then does two things from the *same* tree:

1. **Emits a self-contained NURL program** that computes each expression
   and prints its exact 64-bit pattern (16 hex digits, MSB first — robust
   to arithmetic-vs-logical shift, so the print path can't mask a bug).
2. **Computes the expected output itself**, in Python, with explicit
   two's-complement / width / signedness semantics (the *oracle*).

`fuzz.sh` compiles each program at **`-O0` and `-O2`** and requires:

```
stdout(-O0) == stdout(-O2) == oracle      (value correctness)
exit(-O0)   == exit(-O2)   == 0           (no crash)
```

Any divergence is a compiler bug. Because the oracle is an independent
implementation, this catches miscompiles that are wrong at *every*
optimisation level (frontend codegen bugs) — not just opt-sensitive ones.

The generator is deterministic per seed, so every failure reproduces
exactly, and is biased toward the fragile surface: width
coercions (`# T` trunc/sext/zext), unsigned arithmetic
(udiv/urem/lshr/icmp-u), and mixed signed/unsigned operands.

No UB is generated: divisors are positive literals (no `/0`, no
`INT_MIN/-1`), shift amounts are `< width`, and `nurlc` emits plain
wrapping `add`/`mul` (no `nsw`/`nuw`), so signed overflow is defined.

## Usage

```sh
# Build the compiler first (needs build/nurlc + stdlib/runtime.o).
./build.sh

# Run 200 seeds (default), 12 expressions each, depth 4:
tools/fuzz/fuzz.sh

# Custom: START COUNT EXPRS DEPTH
tools/fuzz/fuzz.sh 1 1000 16 6

# Inspect / reproduce one seed:
python3 tools/fuzz/gen.py 42 --exprs 12 --depth 5            # the program
python3 tools/fuzz/gen.py 42 --exprs 12 --depth 5 --oracle   # expected output
```

Failures are saved under `tools/fuzz/failures/` as `seed_N.nu` +
`seed_N.expected` + `seed_N.out0/.out2` + `seed_N.diff_o0` for triage.

## Whose is a part (`own_parts.py`)

`python3 tools/fuzz/own_parts.py [--only REGEX] [--sample N --seed S]` compiles
and runs programs of four families under ASan and LSan: a returned literal with
a field of its own beside one it was lent, a literal nested in one, a field
given to a copy that borrows its struct, and a payload read by its number that
may not be there. A program is right where it is refused for one of the reasons
in `REFUSED`, or where it runs clean with as many destructors as values made.
`--show NAME` prints one. There are some 17,000; fuzz.yml draws 4,000 a run,
other ones each time. `KNOWN` names, by its task, what is known to go wrong.

## Whose is what a function hands back (`handback.py`)

`python3 tools/fuzz/handback.py [--only TEXT] [--show NAME]` compiles 32122
functions that hand a value back and runs each under ASan and LSan. The value is
a part of a parameter (a field, an element, a payload …), of one the function
takes over, or one it made, reached directly or through a second name, an inner
block, an arm or a call; it goes back in 56 ways: `^`, a call, a block, a join, a
name `=` pointed elsewhere, falling off the end. The way must not matter. The
caller pushes into the result and then looks at the original, so a lend that
became a copy is found too: the sanitizers see nothing wrong with one. A second
family hands back literals: a struct, bare, in an option, an enum or an arm, over
every pair of 16 ways to name a field. One with a value of its own must own every
field, one without must lend them all. A third hands back a `: ~` name that
begins as one of 12 things, the function's own or lent to it, and is given two
others under two conditions: the result is whose the value is that the name
holds on that path, not whose the last `=` in the text gave it. One of the
eight types cannot be copied: what is refused of it is listed in
`handback.refused`, so a new refusal is a finding, and the program counts that
each value's destructor runs once. `--refused` compiles the listed ones too (the
weekly run does) and finds those that are not refused any more; `--write` writes
the list anew. It says nothing of raw strings and slices, and of a closure only
as a field.

## Closures in closures (`clofuzz.py`)

The matrix below makes no closure that holds another. This makes functions at
random out of closures that grow a Vec or replace an Rc's payload, closures
whose capture has a `% Drop`, and closures that wrap those to any depth: bound,
kept in a field, a Vec or an option, lent to a function or given to it, run, given
a new value and released, with views of the same values read in between. What
nurlc accepts is built with the sanitizers and run; a report is a hole.

```sh
python3 tools/fuzz/clofuzz.py --count 5000 --seed 4                  # a sample
python3 tools/fuzz/clofuzz.py --base v0.109.1 --keep /tmp/programs   # …and what v0.109.1 does with it
python3 tools/fuzz/clofuzz.py --made --count 5000 --seed 4           # closures that make closures
```

`--made` is another family: closures that make closures and views, that wrap one they are
given, and makers of those, out of options, Vecs, structs, Rcs, HashMaps and trait objects,
through functions made at random too. Every term is made by its type, and about a quarter of
the programs are accepted.

With `--base` it fails only for a program that the base refuses or has right, which is how CI
runs it on a change of the compiler or the library.

## Views in the parts of structs (`partfuzz.py`)

Functions that take structs apart and put others together, with views in their fields:
read at once or in steps, by other functions, stored through an `inout`. The generator
follows where each view came from, so it knows of every program whether it reads a view of
a value that has gone. nurlc must refuse each of those; how many right ones it refuses is
printed. Nothing is run.

```sh
python3 tools/fuzz/partfuzz.py --count 4000 --seed 2                 # a sample
python3 tools/fuzz/partfuzz.py --base v0.109.1 --keep /tmp/programs  # …and what v0.109.1 says of it
```

## What leaves a container (`containers.py`)

Each container and handle of the library, each of its functions by which an element leaves it,
and three kinds of element whose release replaces a value that is viewed: a closure whose
capture has a `% Drop`, a struct with such a closure, and a value with a `% Drop`. Then each
container of views, whose value is given another before the view is read out. 508 programs;
what nurlc has to say of each is known, and nothing is run. A new function of a container
gets a line in `CONTAINERS`.

```sh
python3 tools/fuzz/containers.py                 # all of them, in seconds
python3 tools/fuzz/containers.py '^map_' --keep /tmp/programs
```

## Ownership matrix (`ownmatrix.py`)

A program of the matrix is one safe function. It reaches a value of one of 23
types by one of 66 sources (a parameter, a cursor, an element, what a call lends
on some runs …), perhaps passes it through a call, a block, a join or a second
name, hands it to one of 34 consumers (a `sink`, a push, a literal, a capture,
`^` …), then reads or replaces the place it came from, in one of five contexts,
and leaves by one of four exits: twelve million programs. nurlc may refuse one. One
it accepts must run clean under ASan and LSan, read the numbers its values
carry, and run each destructor once.

```sh
python3 tools/fuzz/ownmatrix.py --count 4000 --seed 7      # a sample
python3 tools/fuzz/ownmatrix.py --base origin/main         # …and what main does with it
python3 tools/fuzz/ownmatrix.py --show H/field/sink/none/top/end      # one program
python3 tools/fuzz/ownmatrix.py --all --type H,oH --consumer push,lit --context top --exit end
```

Some of these programs are wrong on main: the holes behind them are in
[`holes/open`](holes/open/README.md). So a plain run's exit status is no gate.
With `--base REF` the same programs run with REF's compiler as well, built from
REF's own snapshot, and only one that REF has right and this compiler has wrong
counts. CI does that with 20,000 programs for every change of the compiler or the
library, against its base commit; the nightly run with 60,000 against the last
release. Each draws a new range and prints its seed. Programs newly refused are
listed and do not fail the run: whether a refusal is right is for the author to
say.

It says nothing of two values in one expression, of a value that goes through
several functions, or of threads. A sample of 20,000 holds each
pair of a source and a consumer once, with one type in one context, so a fault
that needs more can pass a pull request's run and turn up on a later night: three
samples were drawn against github#3731, which had brought three such faults, and
two of them showed one. A type or a form that a
hole found by hand needs belongs in `TYPES`, `sources` or `consumers`.

## Two compilers over ownership (`owndiff.py`)

A change to the ownership engine that means to change no verdict - a faster walk,
a fact found once, a merge of two branches that both touched a rule - has only
the compiler it started from to be held to. `owndiff.py` writes typed programs:
every name is bound and every argument has its parameter's type, so what is
refused in them is mostly refused by the engine. Views stored in structs, parts
replaced, moves in one arm of a branch, functions that call one another with
`inout` and `sink`, closures that change what they are handed. Both compilers
must refuse the same ones, at the same lines, with the same IR for the rest.

```sh
python3 tools/fuzz/owndiff.py --base origin/main            # 4 000 programs
python3 tools/fuzz/owndiff.py --with other/build/nurlc --n 24000 --seed 3
python3 tools/fuzz/owndiff.py --show 3.12403                # that program
```

A program with another verdict is kept in `--out`, and the run exits 1. It does not
say which compiler is right: that is for the author to find. Where a borrowed value
ends in several places, the two may name different ones; those are counted apart
and do not fail the run.

It is worth its half a minute after a merge without conflicts. Two branches that
each kept every verdict can lose one together: a way out taken early in one, a
question added behind it in the other.

## Fault injection (`faults.sh`)

`tools/fuzz/faults.sh [--all] [--seeds "1 2 3"] [NAME…]` runs tests of the
corpus with `faults.c` preloaded, which gives one call in three an answer the
kernel may give but seldom does: a part of a read or a write (`short`), EINTR
from a call that sleeps on a socket, a pipe or a terminal (`eintr`), the same
from a file as on NFS or FUSE (`slowfs`). The oracle is the test's own golden.
Only legal answers count, or a failure proves nothing: the head of `faults.c`
lists what is left alone and why. libc's own calls (`printf`, `getline`) do not
pass through a preloaded library; `tools/tests/test_signals_io.py` sends real
signals to programs asleep in those. Not covered: failed calls (a full disk, no
memory) and other systems than Linux with glibc.

## The library against other implementations (`libdiff.py`)

`python3 tools/fuzz/libdiff.py [--seed N] [--n ROUNDS] [--only GROUPS]` feeds
generated inputs to one NURL program (`libdiff.nu`, built with ASan and UBSan)
that applies library functions to them, and compares the answers with Python's:
numbers and their text, UTF-8, encodings, paths and versions, bigint and
decimal, dates, time zones, JSON, YAML, TOML, XML, CBOR, MessagePack, deflate,
CSV, regular expressions, sorting and the containers (`--list` says what each
group leaves out). It finds a wrong answer, a value lost between writing and
reading, a valid input refused, and an input that corrupts memory. Where the
library documents another behaviour, the check takes the documented one.

It says nothing about functions no operation calls. To add one: an operation in
`libdiff.nu`, and in `libdiff.py` a line that makes its inputs and knows the
answer. YAML, CBOR and MessagePack are compared only where PyYAML, cbor2 and
msgpack are installed; the last line says so if they are not.

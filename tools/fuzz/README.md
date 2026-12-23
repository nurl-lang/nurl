# tools/fuzz — fuzzing for nurlc and the stdlib parsers

Four fuzzers, all run weekly (and on demand) by
[`.github/workflows/fuzz.yml`](../../.github/workflows/fuzz.yml), never as a
per-PR gate. Any finding fails the run and uploads its reproducer inputs
from `failures/` as an artifact. After every run the workflow renders
[`FUZZRESULTS.md`](https://github.com/nurl-lang/nurl/blob/bench-data/FUZZRESULTS.md) via `report.py` and publishes it to
the `bench-data` branch (the same publish-the-evidence flow `bench.yml`
uses); the curated log
of real bugs lives in [`FINDINGS.json`](FINDINGS.json).

1. **Differential miscompile fuzzer, integer** (`fuzz.sh` + `gen.py`) —
   described below: oracle-backed hunt for silent integer/float miscompiles.
2. **Differential miscompile fuzzer, structural** (`FUZZ_GEN=struct fuzz.sh`
   + `genprog.py`) — whole programs over the structural surface: enums with
   N-ary mixed payloads (`i8…u64`, `f`, `s`), match with guards / literal
   constraints / or-patterns, struct field writes, **nested aggregates and
   struct-payload enums**, **generic functions and generic structs**
   instantiated at every sized type (and at a concrete struct whose *name*
   is tparam-shaped), **`?T` and `!T E` with `\` try-propagation**,
   **traits** with a required method, a default method and a bounded
   generic, closures (creation-time scalar capture), while/foreach loops
   **with `break` and `continue`**, `;` defer (reachability-armed, LIFO),
   `% Drop` destructors across scope shapes **and inside a container a
   struct holds (a Vec, a Vec of Vecs, a Box, an option, an enum payload —
   h209)**, string/Vec/slice ownership
   traffic **including containers whose element is a struct**, helper calls
   and self-recursion. The same script is the statement-level oracle.
   `FUZZ_SAN_EVERY=N` additionally builds every Nth seed with
   ASan+LSan+UBSan and runs it leak-detection-on: a leak or UAF in the
   generated ownership traffic is a finding even when stdout matches — this
   is the leg that hunts auto-drop bugs. `FUZZ_WASM_EVERY=N` compiles every
   Nth seed to wasm32-wasi (`packages/wasmbuilder`) and runs it under the
   reference wasmtime — a THIRD independent execution environment against
   the same oracle, hunting target-dependent codegen (32-bit pointers, i64
   payload slots). Requires zig + wasmtime.
3. **Inverse oracle** (`FUZZ_GEN=reject fuzz.sh` + `genreject.py`) — the
   other direction. The differential fuzzers emit VALID programs and ask
   whether the answer is right; this emits programs that are **ownership
   violations by construction** and asks whether they are caught. That is
   the question a borrow checker is actually judged on, and the only one
   whose failures are silent: a missed rejection compiles, runs, and
   corrupts the heap.

   A small set of violation CORES (alias double free, one binding freed
   twice, use after move, `String` double free, loop-carried free, iterator
   invalidation) is crossed with every CONTEXT the language offers (`?`
   arms, `~` loops, foreach bodies, bare blocks, `;` defers, `??` arms,
   helpers, generic bodies, trait methods, closure bodies) and nested: one
   bug written every way the language allows.

   The oracle is a diagnostic **marker**, not an output — the compile must
   fail *and* the message must be the one that violation deserves, so a
   syntax error in the generator cannot pass for a working checker. Both
   holes it found (§ Bugs found 2026-08-26) had been silent for as long as
   the constructs existed.

**Not random: `lend_forms.py`.** A table rather than a generator: every way a
value comes to be borrowed (an element, a payload, a field, a parameter, what a
call or a join lends, each also under a name that hides its owner's) by every
way one is taken on (stored in a binding that outlives the owner, handed back,
put in a literal, given to a `sink`, captured), for five kinds of value. Each
combination must run clean under the sanitizers, with its owner still holding its
value or, where the value was taken out of a slot, that slot empty; or it must be
refused and listed in `lend_forms.refused`. A form that is neither yet is
listed there as `open`, with its task and the faults it is known for: it passes
with those and with no other (one with `aborted` among them ended its run at the
fault, so its leaks are not known). It takes about a minute, so CI's
`build-gates` job runs it, on every change that touches code and on everything
that goes through the merge queue (`--only REGEX` for some of it, `--keep DIR` to
look at the programs).

2b. **Reducer** (`reduce.py`) — not a fuzzer: the thing that makes a finding
   usable. Called automatically by `fuzz.sh` on every finding; see
   [Reducing a finding](#reducing-a-finding-reducepy) below.

3b. **Token-deletion robustness** (`mutate_delete.py`) — not a differential
   fuzzer and not a gate: it takes programs that compile, blanks one token
   at a time, and requires the compiler to ANSWER each mutant — reject the
   file, or emit the `main` the source still declares. A clean exit whose
   module has lost main means the construct under the deleted token
   swallowed it; a timeout means the parser spun. Deletion is the mutation
   that matters because it produces the truncations people actually write —
   a missing brace, a missing bracket — and the invariant needs no oracle.

   ```bash
   python3 tools/fuzz/mutate_delete.py --files 40
   ```

   Its first run found a HANG: deleting the `]` from a call's generic
   type-argument list (`( vec_new [i )`) spun the type-argument walk on
   TT_EOF forever. One finding in ~80,000 mutants, which is also a result
   about the parser — every other truncation was already answered.

   The harness copies the corpus out of the tree and runs against a private
   copy of `build/nurlc`, so a concurrent `./build.sh` cannot replace the
   binary underneath it and a mutant can never be left in `compiler/tests/`.

3c. **Type matrix** (`typematrix.py`) — every construct with a value of
   every type in every one of its places, instead of random programs: a
   type confusion is a pair, this construct and that type, and the pairs
   can be listed. What nurlc accepts, LLVM must accept; what it refuses
   must have a position, the source line and a caret, and none of the
   compiler's own spellings (`i8*`, `%r4`). With `--cures` the code of the
   error's "Write '…'" is put in the value's place, and the program must
   compile. All 140 000 programs take about 25 minutes on 4 cores;
   `--shard K/N` runs a part and `--only REGEX` one construct.

   ```bash
   python3 tools/fuzz/typematrix.py --cures --out /tmp/matrix
   ```

   A new construct is a line in `ONE` (one place), `DECLARED` (a place of a
   declared type), `TWO` (two places) or `OWN` (a value in uses of its own
   type); a new type is a line in `TYPES`.

4. **Mutational parser fuzzer** (`fuzz_parsers.sh` + `fuzz_parsers.py` +
   `parse_harness.nu`) — the untrusted-input parsers, data formats and
   network protocols, against an ASan+UBSan+LSan harness; a crash /
   out-of-bounds / UB / leak / oversized allocation / hang is a bug. See
   [Parser fuzzer](#parser-fuzzer--targets-inputs-triage) below. Run it
   locally with `./tools/fuzz/fuzz_parsers.sh [SEED] [ITERS] [TIMEOUT]`
   after `./build.sh`.

All are deterministic per seed, so a finding reproduces. Seed corpora live
in-tree (`gen.py` / `genprog.py` generators; `fuzz_parsers.py`'s
`TEXT_SEEDS`/`BINARY_SEEDS`, its protocol generators and `corpus/`).

## Parser fuzzer — targets, inputs, triage

Every file under `stdlib/` is trusted by path and uses raw memory freely,
so a memory-safe program's remaining memory bugs live in the stdlib code
that parses bytes somebody else chose. Those are the targets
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

A raw seed is 150–400 lines across a dozen unrelated features, and the bug is
usually two of them interacting. Working out which two by hand costs more than
the fix does, so `fuzz.sh` shrinks every finding before filing it: alongside
`failures/struct_seed_N.nu` you get `failures/struct_seed_N.min.nu`, typically
a few dozen lines. The closure-drop miscompile of 2026-08-26 came out of a
397-line seed as 23 lines in 19 seconds — the enum, the closure and nothing
else.

Reduction is ddmin over **statements** (brace-balanced groups, so a five-line
`??` block is one deletable item) and then over lines, repeated until a whole
sweep changes nothing.

The property must survive line deletion or the reducer converges on a
different bug, so it is fingerprinted from the *original* failure — the
normalised error message, the ASan report kind, or the specific expectation
that disagreed — and every candidate must reproduce **that**. Without the
fingerprint, "does not compile" is true of almost any mangled program and
ddmin cheerfully reports a four-line file whose only problem is an undefined
identifier it created itself.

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
then cannot desynchronise the checks that remain — which is exactly what
deleting a line would do to the external oracle file, and why a "wrong at
every optimisation level" miscompile could not be reduced before.

```bash
python3 tools/fuzz/genprog.py 684 --selfcheck > bug.nu
tools/fuzz/reduce.py bug.nu --mode check -o bug.min.nu
```

`--max-tests` bounds the compile budget (default 400, ~20–60 s); it stops with
whatever it has rather than running unbounded, so CI can always call it.
`FUZZ_REDUCE=0` turns reduction off, `FUZZ_REDUCE_TESTS` sets the budget. The
wasm leg is not reduced — its property needs wasmbuilder and wasmtime in the
loop — so those findings keep the full program only.

## Differential fuzzer — how it works

`gen.py` builds a random **integer expression tree** over NURL's sized
types (`i8 i16 i32 i64 u u16 u32 u64`) and operators (`+ - * / % & | << >>`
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
exactly, and is biased toward the historically fragile surface: width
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

## Whose is what a function hands back (`handback.py`)

`python3 tools/fuzz/handback.py [--only TEXT] [--show NAME]` compiles 14,321
functions that hand a value back and runs each under ASan and LSan. The value is
a part of a parameter (a field, an element, a payload …), of one the function
takes over, or one it made, reached directly or through a second name, an inner
block, an arm or a call; it goes back in 53 ways: `^`, a call, a block, a join, a
name `=` pointed elsewhere, falling off the end. The way must not matter. The
caller pushes into the result and then looks at the original, so a lend that
became a copy is found too: the sanitizers see nothing wrong with one. A second
family hands back literals: a struct, bare, in an option, an enum or an arm, over
every pair of 16 ways to name a field. One with a value of its own must own every
field, one without must lend them all. A third hands back a `: ~` name that
begins as one of 12 things, the function's own or lent to it, and is given two
others under two conditions: the result is whose the value is that the name
holds on that path, not whose the last `=` in the text gave it. It says
nothing of types without a copy, whose returns are often refused
(`tools/fuzz/holes/`), of raw strings and slices, and of closures.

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

## Probe dimensions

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

## Bugs found (2026-06-02)

Seven silent miscompiles, all fixed at the root in `compiler/nurlc.nu`;
locked in by `compiler/tests/cast_signedness.nu` + `cast_int_float.nu` +
`struct_field_signedness.nu`.
Every one is the same underlying hazard: **the LLVM integer type cannot
carry NURL's signedness, so it must ride the `__last_unsigned__`
side-channel — and any path that forgets to set/clear it miscompiles.**

1. `# i64 # u 217` sign-extended an unsigned byte (−39, not 217). A nested
   cast-to-unsigned never set `__last_unsigned__`.
2. Signed `i8` arithmetic treated as unsigned: `gen_binary` inferred
   unsignedness from the LLVM type `i8`, which both `u` and signed `i8`
   share. Signed i8 `/ % >> <` picked udiv/urem/lshr/icmp-u.
3. Unsigned int → float used `sitofp` (unsigned values went negative).
4. Float → int ignored target signedness (no `fptoui`).
5. A float result leaked its source int's stale unsigned flag into a later
   `*`/`/` (negative product divided with `udiv`).
6. Reading an unsigned struct field sign-extended (`gen_member` didn't
   surface the field's signedness).
7. Constructing a wider field from a narrower unsigned value sign-extended
   (`gen_agg_lit` field-store hardcoded `sext`).

## Bugs found (2026-08-03, structural generator bring-up)

Four more, all fixed at the root the same day (see `FINDINGS.json` and the
regression tests named there): a `;` defer disabling every auto-drop in its
function (leak class), scoped defers emitting a branch to a nonexistent
cleanup block (invalid IR), field/element stores skipping width coercion
(invalid IR), and non-canonical narrow-int enum payload slots making a
match literal constraint disagree with the arm's own payload binding
(miscompile class).

## Bugs found (2026-09-14, inverse oracle — first weekly CI catch)

The first finding from the scheduled run rather than a hand-launched one:
**12 of 400 reject seeds compiled clean**, and all twelve were the same
hole in a different costume — a definite double free or use-after-move
written inside a `;` defer body, where the defer itself sits in a `?` arm,
a `??` arm, a `~` body or a foreach body.

A defer body is not analysed where it is written; it is *replayed* at the
function's exit, against the ownership holding there, so the walk needs to
know which sites are armed. That was carried in the lattice as a synthetic
per-site flag — and only a site whose flag is **definitely** `Moved` at the
exit was replayed. Each of the four nesting contexts loses that:

* a `?` arm joins armed with unarmed and gets `MaybeMoved`;
* a `??` arm is walked in isolation and its exit state discarded entirely;
* a `~` / foreach body drops the flag as loop-local (it has no `pre` entry).

So the body was never walked at all — not conservatively, not partially.
`;` at function top level was checked; `;` one brace deeper was not.

The fix keeps the conservative reading of *arming* and separates it from the
body: arming is conditional, the body is not. If the site runs at all, its
own statements run in order, so a violation between bindings the body itself
declares is unconditional. Any site the exit replay did not reach is now
swept from an **empty** state — the same rule `??` arms already use — where
only a binding with its own `let` row inside the body is tracked, nothing an
outer name does can fire, and the resulting state is discarded rather than
merged back. (`borrow_defer_nested_context.nu`, all four contexts in one
file; 400/400 after the fix.)

## Bugs found (2026-08-26, inverse oracle)

Two borrow-checker soundness holes, each a **definite** double free that the
checker rejects everywhere else and accepted here — compiling clean and
segfaulting in the allocator at run time:

1. **Inside a `??` arm.** Arms bind payload variables with no `let` row, so
   descending with the outer flat name-keyed state would conflate an arm's
   `v` with a same-named binding outside; the whole match was a black box.
   Fixed by walking each arm from an EMPTY state — only a binding with its
   own `let` row inside the arm is tracked, and that is arm-local by
   construction. (`borrow_match_arm_double_free.nu`)
2. **Inside a closure body.** One flag meant both "this belongs to the
   closure, not the enclosing function" and "record nothing", so the checker
   was off for everything written in a closure. Fixed by giving the body its
   own recording context and its own analyze pass — a closure is its own
   function. (`borrow_closure_body_double_free.nu`)

The same sweep also turned up a language trap: a generic named `[T]` has its
value-position `T` — the boolean literal — rewritten by monomorphisation, so
`? T { … }` becomes `? i { … }` and fails against source nobody wrote. The
diagnostic now names the collision (`diag_generic_tparam_bool_name.nu`).

## Bugs found (2026-08-26, structural surface wave 2)

Extending `genprog.py` past scalars — nested aggregates, generic
instantiation, `?T`/`!T E`, traits, loop control, containers of structs —
turned up three more, each fixed at the root with its own regression test:

1. **A closure body dropped the enclosing frame's values.** A `^`-bodied
   closure literal written after an owned value (`% Drop`, String, owned
   struct field) ended the *lifted* function with the outer frame's drop
   battery, loading an alloca that only exists in the caller. Invalid IR at
   best; use-after-scope plus a double drop had the register resolved. Found
   in 3 of the first 25 seeds, as soon as the generator started putting
   droppable aggregates at function scope. (`closure_body_outer_drops.nu`)
2. **`break` / `continue` were rejected in every foreach body**, though the
   spec scopes both to "the innermost enclosing `~` loop body". The foreach's
   hidden index bump lived in the body's fall-through, so a `continue` would
   have skipped it; the bump now has its own landing pad.
   (`foreach_break_continue.nu`)
3. **A struct whose NAME is tparam-shaped** (`P`, `Q3`) could not be a
   generic type argument: instantiation was decided by spelling, so
   `( Vec P )` was skipped as still-abstract and the program died on
   `type 'Vec__P' has no field 'ctl'` pointing into the stdlib. Now decided
   by scope. (`generic_short_type_name.nu`)

The last two were found by hand-probing the surface while writing the
generators for it — which is the honest reason to write the generators.

## Bugs found (2026-10-21, network parser targets)

Two, both fixed at the source the same day (see `FINDINGS.json`):

1. **HTTP/1.1 client chunk size wrapped i64** (`http1resp`, minutes into
   its first run): `__hp_parse_chunk_size` in `stdlib/ext/http_pure.nu`
   accumulated hex digits with no ceiling, so a 16–17-digit size became a
   negative `chunk_remaining`, and the body copy moved the read position
   2^62 bytes back — an ASan SEGV, and a crash on a plain build too, from
   one response. Fixed with a 2^48 ceiling, strict size-line syntax, a
   checked CRLF after the data, and caps on size / trailer lines and on
   the response head (`http_client_chunked_strict`).
2. **RSA verify did unbounded work on a peer's key**, found while chasing
   the `csr` target's low throughput: nothing bounded the modulus or the
   exponent a certificate chain or CSR carries, and the modpow cost grows
   with bits(e) · bits(n)^2 — a 600-bit exponent took most of a second per
   signature at 2048 bits, some 50× an `e = 65537` check, with nothing to
   stop the modulus growing too. `e = 1` (sig = EM verifies anything)
   was accepted as well. `stdlib/std/rsa.nu`
   now refuses a modulus over 8192 bits and an exponent outside odd
   3 .. 2^32−1 (`rsa_pubkey_bounds`).

## Ownership matrix (`ownmatrix.py`)

Who owns a value, over every way to reach it and to hand it on. A program is one
safe function: it reaches a value of a TYPE by a SOURCE, hands it to a CONSUMER,
does something AFTER with the place it came from, in a CONTEXT, and leaves by an
EXIT: 850,000 of them. nurlc may refuse the function. One it accepts must touch
no freed memory and leak nothing (ASan, LSan), read the numbers its source and
consumer imply, and run the destructor of every value once.

```sh
python3 tools/fuzz/ownmatrix.py --count 4000 --seed 7      # a sample
python3 tools/fuzz/ownmatrix.py --base origin/main         # …and what main does with it
python3 tools/fuzz/ownmatrix.py --show H/field/sink/none/top/end      # one program
python3 tools/fuzz/ownmatrix.py --type H,oH --consumer push,lit --all --context top --exit end
```

Thousands of these programs are wrong on main (`docs/LIMITATIONS.md` has the
holes behind them), so the exit status of a plain run is no gate. With `--base
REF` the same programs run with REF's compiler too, built from its commit, and
only a program REF has right and this compiler has wrong counts. CI does that for
every pull request that changes the compiler (3,000 programs, another sample
each run), the weekly run with 30,000 against the last release. `--base` lists
newly refused programs as well; whether a refusal is right is for the author to
say.

What it cannot say: two values in one expression, a source within a source, a
value that goes through several functions, threads. Its types are the ones in
`TYPES`; a hole found by hand in a type or a form it lacks belongs in here.

## Scope / future

Covers integer + int↔float value semantics (`gen.py`) and the structural
surface (`genprog.py`), each executed natively at `-O0`/`-O2` and, on
sampled seeds, sanitized and on wasm32-wasi, with every finding reduced
before it is filed. Natural extensions (tracked in TODO.md): float
*arithmetic* with a rounding-aware oracle, trait-object (`dyn`) dispatch,
threads / `Arc` traffic against a deterministic oracle, and borrow-checker
soundness fuzzing (generate programs that MUST be rejected — the inverse
oracle, where a program that *compiles* is the finding).

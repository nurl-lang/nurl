# nwasm — a WebAssembly runtime in pure NURL

A from-scratch WebAssembly runtime written entirely in NURL — no libwasm, no
embedded engine, no external runtime binary. It decodes a wasm module and
executes its bytecode directly, in-process.

The motivation: NURL already compiles to `wasm32-wasi`, and packages like
[`swarm-mcp`](../swarm-mcp) ship compute kernels as wasm. A pure-NURL runtime
removes the external dependency — a worker (or any NURL program) can host a
wasm module itself, including inside a NURL unikernel guest.

The CLI mirrors the subset of the reference `wasmtime` interface that this
runtime covers, so it is a drop-in for `run --dir/--env/--fuel/--invoke`
usage. (`wasmtime` here means the external Bytecode Alliance runtime; it is
this project's cross-check oracle and benchmark baseline, nothing more.)

## Usage

```sh
# WASI command mode: run a wasm32-wasi module's _start (argv = module + args)
nwasm run [--dir <path>]… [--env NAME=VALUE]… [--fuel N] [--allow-gpu] [--allow-net] hello.wasm [args…]

# Direct mode: invoke an exported function with integer / float args
nwasm run --invoke <export> <module.wasm> [args…]

# Check a module and run nothing: exit code 1 and the reason when it is not valid
nwasm validate <module.wasm>
```

```sh
# WASI command: prints to stdout, exits with the program's code
nwasm run hello.wasm                           # → hello from wasm
# with a preopened directory, the module can read host files
nwasm run --dir . cat.wasm input.txt           # → (contents of input.txt)

# add(i32,i32) → i32
nwasm run --invoke add  add.wasm 40 2          # → 42
# sumto(i64) → i64   (a loop: Σ 1..n)
nwasm run --invoke sumto sum.wasm 100000       # → 5000050000
# max(i32,i32) → i32  (if/else)
nwasm run --invoke max  max.wasm 3 9           # → 9
```

## What it implements

**Decoder** (`src/module.nu`) — magic/version, LEB128 (signed + unsigned), the
type / import / function / table / memory / global / export / start / element /
code / data sections, and the custom `name` section (function names for trap
backtraces). Imports other than functions and more than one table are clean
decode errors.
Unknown sections are skipped.

**Interpreter** (`src/interp.nu`) — a stack machine over 64-bit integer cells,
driven on an **explicit frame stack**, so guest recursion never grows the host's
native stack (depth-limited, optionally fuel-metered; 1M-deep guest recursion is
verified).

Function bodies are **predecoded on first call into register form**. wasm
validation guarantees a static stack height everywhere, so the value at height
*h* lives in slot (locals + *h*) of one flat per-frame array and every record
carries absolute slot indices:

- `local.get` is **forwarded** — it records that this stack height *is* the
  local's slot and emits nothing, so the consumer reads the local directly.
- `i32.const` names no record either: a pre-scan interns the body's distinct
  constants into a **constant pool** the frame reserves between the locals and
  the operand stack, and the const becomes an alias to that slot.
- `local.set` writes no record: the instruction that produced the value is
  retargeted to write the local, so the copy disappears into its producer.
- `block` / `loop` / `end` emit nothing; branches are direct jumps carrying
  statically-computed result moves.
- A compare feeding a `br_if` is **rewritten in place** into a branch that does
  its own test.
- An `i32.add` that computes a load's address is **folded into the load** as a
  fourth (index) operand.

The result is no value-stack traffic anywhere — floats and the int↔float
conversions are register-form too — no runtime control stack, and no LEB128 or
end-scanning at execution time. Each record keeps its original byte offset, so
trap backtraces still point into the module image.

Execution runs two loops, not one: the outer owns the frame stack, the inner
owns the records of a single frame and its condition is a single compare.
Dispatch is **one jump table** with the work inline in each arm, over a dense
internal opcode space (`__iop`, one table lookup per instruction at predecode
time) ordered by measured frequency, so the ~56 opcodes that are 99 % of what a
compiled module executes share one bounds check and one table.

Instantiation is one zero-filled allocation of the declared memory minimum plus
one `memcpy` per data segment, so start-up does not scale with the size of the
guest's heap.

### Instruction coverage

- **Structured control flow**: `block`, `loop`, `if`/`else`, `br`, `br_if`,
  `br_table`, `return`, `end` — **multi-value** block types included
  (s33-encoded type-section indices; branches carry a loop's params / a block's
  results).
- **The full integer set** with spec-correct traps: divide-by-zero and
  `INT_MIN/−1` trap, `INT_MIN rem −1` is 0; signed **and** unsigned
  `div`/`rem`/`shr`/compares, `rotl`/`rotr`, `clz`/`ctz`/`popcnt`,
  sign-extension ops, i32 results wrapped to 32 bits.
- **`call` / `call_indirect`** (the latter with the runtime **signature
  check**); a call leaves the inner loop, so nothing on the record path pays
  for it.
- **Linear memory**: all sized loads/stores, `memory.size`/`memory.grow`
  (declared max + wasm32 limit honoured, −1 past them), **bulk memory**
  (`memory.copy`/`fill`/`init` with up-front bounds checks, `data.drop`,
  passive data segments), active data segments applied at instantiation.
- **Globals**, **tables** + reference types: `table.get/set/grow/size/`
  `fill/copy/init`, `elem.drop`, `ref.null`/`ref.is_null`/`ref.func`, typed
  `select`; all element-segment encodings (active/passive/declared, index- and
  expression-form).
- **Floats** — register form like the integer core, full f32/f64 arithmetic and
  conversions with IEEE-correct semantics: NaN-aware comparisons (`ne` true on
  unordered), canonical-NaN `min`/`max` with ±0 ordering, **trapping**
  float→int truncation (NaN / out-of-range) and true **saturating** `trunc_sat`
  forms, unsigned `convert_i64_u` via halve-with-sticky-bit (matches LLVM's
  lowering).
- **Atomics** — the `0xfe` family; see [Threads](#threads-wasi-threads).
- **Imports + WASI** (`wasi_snapshot_preview1`, module name checked):
  `proc_exit`, `fd_write`/`fd_read`/`fd_seek`/`fd_tell`/`fd_pread`/`fd_pwrite`/
  `fd_sync`/`fd_datasync`/`fd_close`/`fd_readdir`, `args_*`, real `environ_*`
  (from repeatable `--env`), real `clock_time_get` (wall + monotonic) and
  `random_get` (OS entropy), `fd_prestat_*`, `fd_fdstat_get`,
  `fd_filestat_get`, `poll_oneoff`.
- **`--dir` preopens + path ops** (repeatable): `path_open` (O_CREAT/O_TRUNC/
  O_EXCL/O_DIRECTORY/O_APPEND semantics, rights-derived writability),
  `path_create_directory` / `path_remove_directory` / `path_unlink_file` /
  `path_rename` / `path_filestat_get`; buffered file writes flush on
  close/sync/`proc_exit`/normal exit.
- **Diagnostics**: traps carry a message plus a wasm **backtrace** (name-section
  names when present). `--fuel N` bounds runaway guests deterministically — the
  unit is one predecoded record, charged where time actually accumulates: each
  backward branch pays its loop body's record count and each call pays one, so
  straight-line code between them runs uncharged (it is bounded by the module
  itself). The trap lands on the back edge or the call rather than mid-body.

- **128-bit vectors** — all of `simd128`. A `v128` takes two slots of the
  frame, the low half first; `src/simd.nu` says what each instruction computes,
  lane by lane, and the JIT has machine code for every one.

Proposals supported: multi-value, bulk memory, reference types, sign extension,
threads/atomics, saturating float→int conversion, 128-bit SIMD.

The official WebAssembly test suite passes on every engine: the 1.0 and 2.0
suites and those of the proposals above, 72 396 assertions on each. Left out are
the modules nwasm cannot instantiate (they import a table, a memory or a global,
or have more than one table) and the tests of the text format. The package's own
suites run modules whose expected results the reference `wasmtime` produced, and
are ASan-clean.

## Robustness against hostile input

The decoder and interpreter are hardened against malformed / adversarial
modules: **every input is memory-safe and terminates** — no input hangs the
decoder or corrupts memory. Concretely:

- **only valid code runs**: the decoder checks the whole module's structure
  (order and size of the sections, integers in their shortest-enough encoding,
  types, limits, indices, constant expressions), and each function's body is
  validated by the specification's algorithm (`src/validate.nu`) before it is
  predecoded for its first call. Both JIT tiers rely on it: every value on the
  operand stack is there and has the type its instruction expects. A function
  that is not valid traps when it is called; `nwasm validate <module.wasm>`
  checks all of a module and runs nothing;
- every vector length / count is validated against the bytes physically
  remaining before anything is allocated (a 10-byte module cannot request a
  2³²-element buffer), and `mem.min` / `table.min` / per-function locals are
  capped to architectural limits — the bound is applied to the count *itself*,
  never to a sum containing it, because a count near 2⁶³ makes
  `so_far + count` wrap negative and slip past a ceiling written as a sum;
- a LEB128 stops contributing after ten groups: past that the value cannot fit
  in 64 bits anyway, and `<< x 64` is poison in LLVM — a corrupted continuation
  byte turning a terminal group into a running one is exactly how a module
  reaches that shift;
- an active data segment that would run past the declared initial memory is
  refused at decode, where the offset, the length and `mem.min` are all in
  hand; instantiation refuses it again rather than copying what fits;
- section sizes and constant-init expressions are bounded — an over-long LEB
  size (which decodes to a negative offset) or an unterminated init expression
  is a clean decode error, not an infinite loop;
- memarg offsets are masked to `u32` so an out-of-bounds access traps rather
  than silently wrapping past the bounds check, and WASI iovec counts / buffer
  lengths are clamped to memory size;
- a function whose frame would need more than 2²⁰ slots is refused with a trap
  rather than predecoded: a ten-byte function can declare a million locals, and
  a record that packs two slot indices into one word needs the index to fit in
  twenty bits;
- an import has whatever signature the module gives it, so every address a host
  function is handed is checked as the 64-bit number it is: outside the memory
  it traps, one near 2⁶³ too, whose sum with a length would wrap;
- a function type has at most 1000 parameters and 1000 results, as everywhere;
- a path stays below the directory it is opened in: absolute paths, `..` that
  climbs out and symbolic links that lead out are refused (`EPERM`), as is
  creating a file through a link that leads nowhere. What is open is checked
  against that directory again each time it is used, so renaming a link to where
  it was opened leads nowhere either. A directory that `--dir` names and that
  is not there holds nothing. This holds against the module, not against another
  program of the host that renames things in the directory meanwhile;
- the `env`/GPU import surface is opt-in (`--allow-gpu`), off by default.

The guest's memory and the pages of generated code are reached through one file,
`src/raw.nu`, whose functions check every address and length against the block
they reach into. What else is not checked by the compiler is the interpreter's
driver with its frames, the entry into generated code and the calls to the
host's sockets and GPU libraries; each such function says why it is sound
(`// SAFETY:`). `tests/sandbox_test.nu` holds modules that try to get out.

`tests/fuzz_valid.py` compares the verdict with the reference's on random and
mutated modules. The decoder was run under an ASan-instrumented mutation fuzzer and an exhaustive
prefix (truncation) sweep of the whole corpus — 7 206 runs over six modules in
the last pass, **zero crashes, zero hangs** — and locked in by
`tests/hardening_test.nu`. The sweep is re-run against every change to the
decoder or the predecoder, the two places a malformed module reaches first.
(`--fuel N` still bounds runaway *valid* guests; an unbounded `loop` runs
forever exactly as it does on any other runtime.)

## Threads (wasi-threads)

A module built for threads — `wasmbuilder --threads` — declares a SHARED
memory, imports `wasi.thread-spawn` and exports `wasi_thread_start`. This
runtime implements that: a spawn creates a host thread with its own instance of
the module — own value stack, frames, table, segments and globals, and
therefore its own `__stack_pointer` — over the *same* linear memory. As the
proposal has it, the module's start function runs in each instance, before
`wasi_thread_start` and on the thread's stack, and a thread whose start
function traps runs nothing else; active data segments are written once, when
the memory is made. A module whose memory is not shared gets no thread. The
host sets that stack pointer from the block the guest passes, because C cannot
assign a wasm global; everything else about the thread is the guest's own libc
code in `stdlib/runtime_ffi.c`.

- **Atomics** (the `0xfe` family) execute: load/store at every width, the six
  read-modify-write groups, cmpxchg, `wait32`/`wait64`/`notify` and `fence`. An
  interpreter cannot borrow the CPU's atomicity for an RMW it performs in three
  steps, so every atomic op takes one process-wide lock — sequentially
  consistent by construction. Unaligned or out-of-bounds atomics trap, as the
  spec says.
- **A shared memory is reserved at its declared maximum** when the module is
  instantiated, and `memory.grow` only raises the addressable bound: growth
  must never move a buffer another thread is reading. The bound is one atomic
  word all threads have; one whose access is past the bound it knows looks
  again before it traps.
- **The host-side tables are shared**: file descriptors, socket handles and
  captured output are the program's, so a file opened by one thread is the same
  fd in another.
- **`poll_oneoff`** is implemented (clock subscriptions sleep, fd subscriptions
  on files and stdio are ready immediately), which is what libc's
  `sleep`/`nanosleep` and every timeout go through.
- **One end for all threads**, as the proposal has it: the first trap or
  `proc_exit` on any thread, or a return from `_start`, ends the program. `nwasm run`
  then exits with 1, the guest's code or 0. A library host is not ended: its
  `exec_func` returns, and `interp_trapped`, `interp_trapmsg` and
  `interp_exit_code` tell what the thread ended the program with. A thread that
  sleeps, waits on an atomic or is in a call on a socket is woken for that; one
  that computes looks after about a million steps. A host whose process is the
  guest's, as the command line's is, says so with `interp_own_process`: an end
  on a thread then ends the process at once.
- **Any other export** may return and leave threads at work. They go on; the
  first instance waits for every one, those included that threads start, before
  it goes.

The guest side is worth knowing about: wasm32's libc allocator is
single-threaded by design and cannot be locked from outside, so a threads build
brings its own — `stdlib/runtime_wasm_alloc.c` defines the whole C allocation
surface behind one futex — and the stdlib's M:N async runtime (fibers) is backed
by one thread per fiber, which is what makes `spawn` + `runtime_run` (the
relay's accept loop, the HTTP server) work.

```sh
wasmbuilder --threads server.nu -o server.wasm
nwasm run --allow-net server.wasm
```

## Sockets (`nurl_net` host imports)

WASI preview1 has no way to open a socket — it can only accept on one the host
preopened — so stdlib's socket layer under `__wasi__` is a set of thin wrappers
over wasm imports in the module `nurl_net`, and this runtime answers them with
the very same `nurl_tcp_*` / `nurl_udp_*` / `nurl_dns_*` runtime entry points a
native build links directly. A NURL program that listens, connects, resolves and
serves works compiled to wasm exactly as it does natively — **including TLS**,
because stdlib's TLS 1.3 is pure NURL and runs inside the guest over these
plaintext sockets.

Two details make the bridge safe to hand an untrusted module:

- **The guest never sees a host handle.** It gets an index into a table of its
  program's; a forged handle can only miss, a UDP socket is none where a TCP one
  belongs, and a socket is released when nothing uses it any more, however often
  the guest lets go of it and whichever of its threads does. (It is also what makes handles work at
  all on wasm32: a host handle is a 64-bit pointer and the guest's stdlib keeps
  socket handles in a pointer-sized field.)
- **Every guest pointer is bounds-checked** against linear memory before the
  host sees it, and host-produced text (peer/local address, DNS answers) is
  copied into a guest-supplied buffer with an explicit cap.

The surface is **off by default**: pass `--allow-net` (embedder API:
`interp_allow_net`), otherwise a `nurl_net` import traps with a message that
says so. Sockets the guest leaves open are closed when the instance is freed.

```sh
nwasm run --allow-net server.wasm     # the guest's listen/accept is ours
```

A module that never touches `std/net.nu` carries no `nurl_net` import at all
(`--gc-sections` drops the unused wrappers), so it still runs on any plain WASI
runtime.

## GPU host imports (CUDA / NVRTC)

A wasm module built from a GPU-using NURL package (`packages/gpu` →
[`onnx`](../onnx) → [`objdet`](../objdet)) imports the CUDA driver + NVRTC
symbols under module `env`. This runtime resolves them to the real `libcuda` /
`libnvrtc` on the host, marshalling guest linear memory ↔ host:

- a pointer parameter is a guest linear-memory offset, and what the library
  reads or writes there has to lie inside the memory, else the call fails with
  `CUDA_ERROR_INVALID_VALUE`; `cuMemcpyHtoD` / `cuMemcpyDtoH` read and write
  guest memory in place;
- opaque handles (`CUcontext` / `CUmodule` / `CUfunction` / `nvrtcProgram`) and
  `CUdeviceptr` travel as raw `i64` values (the portable handle model in
  `packages/gpu`, so nothing truncates on wasm's 32-bit pointers); a handle the
  library did not give this program, or that is gone, fails the call. A module
  goes with the context it was loaded in, and its functions with it;
- `cuLaunchKernel`'s guest `void**` argument array is reconstructed as a host
  `void**`, each entry of which leads to as many readable bytes as a kernel's
  parameters may have. A launch hands on 256 arguments; a kernel whose image
  says that it has more is refused, and one that does not say it reads zeros
  for the rest. An argument that is null or lies outside the guest's memory is
  the exception to the first rule: the kernel is launched and reads zeros, and
  no error says so. Streams and `extra` are refused.

`nurl.sh` auto-links `libcuda`/`libnvrtc` when these symbols appear and links
stub objects on a GPU-less host, so `nwasm` always builds; a guest then just
sees non-zero `CUresult` codes.

The `env`/GPU import surface is **off by default**: the bridge checks what the
guest hands to `libcuda`, but nobody checks what a kernel does on the device.
Allow it for kernels you trust. Pass `--allow-gpu` to enable it (the
embedder API is `interp_allow_gpu`); without it, an `env` import traps cleanly.

```sh
# a GPU wasm module runs its kernels on the real device through this runtime
nwasm run --allow-gpu --dir . infer.wasm   # onnx forward pass on the GPU
```

Verified on an RTX 4090: a self-contained vector-add (NVRTC compile → module
load → alloc → HtoD → launch → DtoH) and the `onnx` package's inference test (a
full GPU forward pass) both run through this runtime with output **identical to
native** — the `onnx` test even matches its onnxruntime reference.

## The JIT

On a hosted x86-64 build the predecoded records are lowered to machine code per
function, when the function has earned it. Compiling a record costs a hundred
times what interpreting it does, and most functions of a large program run a
few times. So the interpreter runs a function first; a call counts as one pass
over its records, and the driver looks every 512 records at which loop it is
in. After 64 passes the function is compiled, and a loop that gets there goes
on in the code, from its head: tier 8 makes an entry there that takes the
interpreter's slots into its registers (`NURL_NWASM_TIER=<passes>` sets the
number; 0 compiles everything at its first call). Everything else —
other architectures, wasm32 builds of `nwasm` itself, metered (`--fuel`) and
shared-memory (threads) runs — executes on the interpreter, which remains the
semantic reference. `NURL_NWASM_JIT=0` turns the JIT off. Two tiers share one
calling convention, one code arena and one call-out protocol, so a function of
either tier calls one of the other directly.

### Tier 8: the register-allocating JIT (`src/rjit.nu`)

The default wherever the code needs no bounds checks — guard-page memory, or
no linear memory at all. A function it cannot lower falls to tier 7.

- **Liveness and webs.** Every record's slot uses and defs are decoded once;
  records split into basic blocks, and a branch that moves values (block
  results, loop parameters) gets an edge block holding them as one parallel
  copy. Slot liveness is solved over the blocks, and each slot's independent
  values are split into *webs*.
- **A place for every read and write, not one per value** (`src/ra.nu`). The
  allocator walks the records with the register file in hand: 12 GPRs and 14 xmm
  registers. When none is free, the value read again furthest from here goes
  to its slot's frame home, where "furthest" follows the loops: a read behind
  the loop is further than any inside it, one around the back edge is as far
  as the way there, and a value made a moment before it is read goes last, so
  that no store and load land on a loop's own dependency chain (ChaCha20's
  and BLAKE2b's state words). A read finds its value in a register, loads it
  back into one, or takes the home as a memory operand.
- **Rare paths cost the common ones little.** How often a block runs is guessed
  from the shape of the code: eight turns a loop, one in eight of them leaving
  it, a way into a block with a call less than half as likely as one into a
  block without. Every store and load is weighed by it.
- **Cold paths cost the hot ones nothing.** A path that ends in `unreachable`
  (a bounds check's panic) counts neither as a read nor as a call to live
  through; what its call destroys is stored on that path. Elsewhere a value
  that has to outlive a call takes a callee-saved register, and one that does
  not is loaded again where it is next read.
- **Loops start with what they end with.** A loop head keeps in registers what
  its loop reads. A loop that pushed something out is walked again, starting
  with what the first walk had in registers at the back edge, so that values
  the loop only passes through wait in memory outside it. It starts with them
  in the registers they come to the loop in; only if the loop then moves them
  about does a third walk take the back edge's registers, and the way in does
  the moving. Where paths meet with different registers, the block takes the
  state that costs the other ways in least, and each edge carries
  the difference in the same parallel copy as its own moves.
- **One store per value, or one per way out**: a home is written behind each
  write of its value or where the value is pushed out, whichever costs less by
  loop depth.
- **A middle end for what wasm cannot say** (`src/mid.nu`): four passes over
  a function's records before registers are allocated, each looking at one
  basic block at a time. A 64×64→128 product, which wasm spells as four
  products and their carries, is one `mulx`. A load of what a store in the
  same block put there takes the value from its register: 128-bit results come
  back through the guest's stack. `x + (p < q)` on unsigned values is a
  carry, so a multi-word addition is `add`, `adc`. And bytes put together in
  reverse order, by any tree of shifts, rotates and masks, are a `bswap`: the
  pass follows each byte to the value it comes from.
- **A `select` is a cmov or a branch** (`src/predict.nu`). A cmov waits for
  its condition, a branch is predicted. In an innermost loop where the
  condition hangs on a load the last turn's choice led to, as in a binary
  search, the branch wins: two turns are timed both ways, by the rule LLVM has
  for x86. Right in front of the loop's end each side then gets a test and a
  way back of its own. So how long a `select` takes can depend on its condition, as it can
  in a native program.
- **Calls.** A tier-8 function with at most five parameters and one result
  gets a register entry (arguments in registers, the result in rax) beside
  the memory entry every other caller uses. Call sites are `call rel32`,
  linked to the callee when it is compiled — every function's code lives in
  one address-space reservation, so every link reaches. Leaves that need no
  frame get none. An i32 argument travels zero-extended, which the move into
  its register does, and an i32 result with anything in its high half: who
  reads that half extends the sign.
- **Calls through the table.** Every slot of the table keeps two words: the
  signature's id and the register entry of the function in it. The first call
  through a slot fills them in, once the function has such an entry, and a
  write to the table empties them. One comparison therefore stands for null
  entry, signature, import and "not compiled yet", and the entry is one load
  behind the index; whatever the comparison refuses goes through the memory
  entry or the bridge, which traps with the interpreter's message.
- **Globals** stand in front of the linear memory's base, which a register
  holds, so reading or writing one is one instruction. The guest cannot
  address them: its addresses are 32 unsigned bits and an offset of as many.
- **Instruction selection.** Division and remainder by a constant become
  shifts or a multiply by the reciprocal; `memory.copy` / `memory.fill` run
  inline when the ranges are in bounds, and 1 to 64 bytes are plain loads and
  stores, the last bytes stored first, so that the guard pages check them and
  a trap comes before anything is written; a compare feeding the selects behind
  it, and a bit test or mask test feeding the branch behind it, become one
  flag-setting instruction (an unsigned `>` / `<=` with its operands
  exchanged, so cmov and setcc read the carry flag alone); an i32 is
  sign-extended only when a consumer reads its high half, and i64 arithmetic
  whose high half no consumer reads runs as 32-bit instructions; an address
  whose high half is provably clear indexes memory as it stands, as every
  pointer argument does; a constant address is part of the
  instruction, and so is a constant in the base of one; a load only the
  operation behind it reads is that operation's memory operand; a `br_table`
  of three cases at most is compares; a loop that copies
  a byte a turn gets sixteen a step in front of it; a 64-bit counter's `i64.eqz; i32.eqz;
  br_if` is a single compare-and-branch; wide
  constants come from a RIP-relative literal pool; a call's result, a return
  value and a second argument are used or made in rax, where the calling
  convention has them. On an x86-64-v3 CPU, shifts and rotates use BMI2
  (`shlx`, `rorx`: no copy first), the bit counts lzcnt/tzcnt and scalar floats the AVX
  three-operand forms (`NURL_NWASM_BMI2=0` keeps baseline x86-64).
- **Vectors** (`src/vec.nu`). A `v128` is one value to liveness, webs and the
  allocator: it lives in an xmm register, is spilled as 16 bytes, and passes
  through calls and branches whole. Its instructions are the VEX forms of an
  x86-64-v3 CPU (and `vpmullq` where it has AVX-512), three operands each, with frame slots, linear memory and
  literals as memory operands; a shuffle becomes the shortest of `pshufd`, an
  interleave, `palignr`, `shufps` and `pshufb` that does it. Tier 7 has no
  vectors: a function with one that tier 8 does not take (on an older CPU, or
  in checked memory) runs in the interpreter.
- `NURL_NWASM_RJIT=0` keeps tier 7; `NURL_NWASM_RJIT_DBG=1` names every
  function tier 8 declined and why; `NURL_NWASM_RJIT_TRACE=<fidx>` prints
  where every read and write of a function went and the moves, loads and
  stores between its records; `NURL_NWASM_MID=<mask>` leaves passes of the
  middle end out (1 products, 2 loads, 4 carries, 8 selects as branches, 16 byte order); `NURL_NWASM_PERFMAP=1` writes
  `/tmp/perf-<pid>.map` so `perf` names JIT frames.

### Tier 7: the template JIT

- **Templates, not an optimizer.** Each record maps to a fixed x86-64 sequence
  against the frame's register file (`disp32(%rbx)` slots); branches patch
  rel32s over a per-function label table, `br_table` becomes a clamped indirect
  jump through a table of absolute addresses, and a one-register cache elides
  the reload when a record's first operand is the value the previous record just
  stored. Constant operands are emitted as immediates, and a compare's flags
  feed the `select`s behind it.
- **Function-wide slot pinning.** The hottest integer slots of a function are
  pinned into callee-saved registers for its whole body, and pure-f64 slots ride
  in `xmm8`–`xmm11`. `NURL_NWASM_PIN=0` keeps every slot in memory (A/B, debug).

### Both tiers

- **A 128-bit multiply is a multiply.** Core wasm has no wide multiply, so a
  C `unsigned __int128`, a Rust `u128` or NURL's `nurl_umulhi` product
  compiles to a call of compiler-rt's `__multi3`, which rebuilds it from four
  32×32 products — half of a Poly1305 or X25519 module's run time. The
  predecoder recognises the two bodies today's toolchains link (LLVM's
  compiler-rt and Rust's compiler-builtins) by their exact bytes, never by
  name, and lowers a direct call to either into one `mul` for the high word
  of the low product, three multiplies and the body's own two stores, in
  its order. Poly1305 and X25519 run 1.8–2.1× faster in every language.
- **The interpreter handles what neither can.** A function with any record
  outside both tiers' sets stays interpreted — per function, not per module.
  Calls out of JIT code (imports, `memory.grow`, the bulk-memory/`fc` bridge)
  go to a handler that does the work with the interpreter's own machinery, so
  every engine always agrees — the correctness gates are byte-identical output
  across all three, including the compiler as a guest (`nurlc.wasm`), and
  `tests/fuzz_diff.sh`, which runs random modules on every engine against the
  reference wasmtime.
- **Traps carry their real message** (`unreachable`, `integer divide by zero`,
  bounds), same text as the interpreter; JIT frames don't record positions, so
  backtraces come from interpreted frames only.
- **Recursion ends in a trap.** Generated code calls on the host's stack and
  keeps its frames in a slab of its own, and the entry's one check bounds
  both: a frame takes at least as much of the slab as its entry pushes on the
  stack, and the slab is taken to be no longer than the stack that is left. A
  call that finds no room runs on the interpreter, whose frames are on the
  heap and whose depth limit is the `call stack exhausted` trap. That holds on
  the main thread, on any other thread and on a fiber.
- **Guard-page memory.** On Linux/x86-64 (glibc, non-ASan) a non-shared linear
  memory is a 16 GiB `PROT_NONE` reservation with the live pages committed in
  place, so the emitted code carries no bounds checks at all: every address a
  masked 32-bit index plus a u32 offset can form lands inside the reservation,
  an access past the committed pages faults, and the runtime's `SIGSEGV` handler
  steers the faulting frame to that function's out-of-bounds stub — the same
  trap, the same message, the explicit check just never executes. Growth never
  moves the base (`memory.grow` is an `mprotect`, not a realloc). Where the
  plumbing is unavailable the memory falls back to a heap buffer, tier 8 steps
  aside and tier 7 emits its checks; `NURL_NWASM_GUARD=0` forces that path.

`NURL_NWASM_JIT_DUMP=1` emits every sealed function as decimal bytes on stderr.

## Performance

Numbers are measured and refreshed by `bench/wasmbench.sh` in the NURL repo;
the current report is [`bench/WASMRESULTS.md`](https://github.com/nurl-lang/nurl/blob/bench-data/bench/WASMRESULTS.md),
which compares this runtime against the reference Cranelift JIT over the same
wasm modules. Two figures worth stating here:

- on the CI runner (AMD EPYC 9V74, 2026-10-09) nwasm 2.4.0 ran all 60 corpus
  modules (20 benchmarks × NURL, C and Rust builds) faster than the reference
  Cranelift JIT, wall clock including start-up (geometric mean 0.58× for the
  NURL modules, 0.62× and 0.56× for the C and Rust ones); the `nurlc.wasm`
  self-compile took 3.7 s against wasmtime's 3.95 s on an i7-5930K, measured
  with 2.3.0 on the 47k-line compiler of the time;
- read any single-machine corpus ratio as "this is what one machine did".
  `wasmbench.sh` measures one revision on one runner, and a runner swap moves
  every column by more than most individual changes do.

## Self-hosting

The NURL compiler runs on this runtime: what `nurlc.wasm` makes of a program
is **byte for byte the native compiler's IR** (`tests/run.sh` checks it on
every engine). Its own source is too much for it: as a wasm module the
compiler needs more memory than the 4 GiB a 32-bit guest can have for it, on
any runtime (AGORA-1658). It then stops loudly (`nurl: out of memory`) rather
than going on with a NULL that address 0 makes writable on wasm32.

## Layout

```
src/module.nu   wasm binary decoder: byte cursor, LEB128, sections (incl. imports), the module model
src/interp.nu   the predecoder, the interpreter, the template JIT (tier 7) and the JIT runtime: control flow, integer + float ops, the WASI host calls
src/rjit.nu     the register-allocating JIT (tier 8): liveness, webs, lowering, the x86-64 encoder
src/ra.nu       its register allocator
src/predict.nu  which selects it turns into a branch
src/mid.nu      its middle end: 128-bit products, store-to-load forwarding, carries,
                byte order
src/main.nu     CLI: WASI command mode (run _start) and direct --invoke mode
```

## Tests

```sh
tests/run.sh          # everything below
tests/run.sh quick    # the unit suites alone, no other tool needed
```

It runs from any directory of a NURL checkout after `./build.sh`; all but
`quick` also need `wasm-tools`, `wasmtime` and `zig` on the path.

- **The unit suites** (`tests/*_test.nu`), each on tier 8, tier 8 without BMI2,
  tier 7, tier 7 without pins, tier 7 with bounds checks and the interpreter.
  One alone: `NURL_STDLIB=<repo> ../../nurl.sh tests/interp_test.nu /tmp/it &&
  /tmp/it`, with `NURL_NWASM_RJIT=0` (tier 7), `NURL_NWASM_JIT=0` (the
  interpreter), `NURL_NWASM_PIN=0`, `NURL_NWASM_GUARD=0` or
  `NURL_NWASM_BMI2=0` in its environment.
- **The GPU bridge** (`tests/gpu_sim.nu`) with a stand-in for the CUDA driver and
  NVRTC in their place (`tests/sim/cuda_sim.c`): it reads all of an image and
  every argument of a launch, and counts calls with a handle that is gone.
- **Calls on sockets** (`tests/net_sim.nu`) that a thread is in: closing all
  sockets ends them, and a slow name server (`tests/sim/slow_dns.c`) holds up
  nobody else.
- **Endless recursion** (`tests/stack_test.nu`) again under stack limits of
  8 MiB, 512 KiB and 200 KiB.
- **Random programs against the reference wasmtime**, on every engine:
  `tests/fuzz_prog.py <nwasm-binary> --n 4000` writes structured programs with
  more live values than registers, `tests/fuzz_diff.sh <nwasm-binary> 400`
  random instructions, called with values that find edges, `tests/divconst_diff.sh <nwasm-binary>` divisions by
  constants.
- **The NURL compiler as a guest**: `nurlc.wasm` compiles programs of the
  compiler's own corpus and this package's decoder, and the IR must be the
  native compiler's.
- **Host imports**: `tests/net_test.sh` runs one socket program native and as
  wasm and compares the output.
- **Threads**: `tests/threads_test.sh` does the same for four threads over one shared heap,
  and for a program that a thread ends.

## License

MIT OR Apache-2.0.

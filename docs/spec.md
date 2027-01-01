# NURL Language Reference

This document is the normative reference for the NURL — Neural Unified
Representation Language — source language, grammar v2.12, as accepted by
`compiler/nurlc.nu`.

It defines what a conformant NURL program is and what it means, at the
level of detail needed to read and write code correctly. Compiler-internal
mechanism (LLVM IR shapes, code generation, the bootstrap) appears only
where it affects observable behaviour. Related documents are listed under
[References](#12-references).

## 1. Conventions

- The **grammar** is given formally in
  [`spec/grammar.ebnf`](../spec/grammar.ebnf). This document does not
  reproduce the EBNF; it summarises and explains it.
- Code snippets in `monospaced` font are NURL source.
- Words in *italics* are technical terms defined elsewhere in the spec.
- "MUST", "SHOULD", "MAY" carry their RFC 2119 meaning.

## 2. Lexical structure

### 2.1 Source files

A NURL source file is a stream of UTF-8 bytes ending in EOF. The file
extension is `.nu`. The compiler accepts files with or without a final
newline.

A source file lexes to a sequence of *tokens* separated by whitespace
and/or comments, terminated by EOF. There are no statement terminators
and no commas anywhere in the language — list elements (function
arguments, struct fields, enum variants, type-parameter lists) are
separated by whitespace.

### 2.2 Whitespace and comments

Whitespace is one or more of space, tab, CR, LF. Whitespace is not
significant except as a token separator. A `-` followed *immediately*
by a digit (no whitespace in between) lexes as the start of a negative
numeric literal; any other `-` is the binary minus operator (§6.1).

Comments start with `//` and run to end of line. There are no block
comments.

### 2.3 Identifiers

A plain identifier is `[A-Za-z_][A-Za-z0-9_]*`.

Adjacent identifiers joined by `::` (no intervening whitespace) merge
into a single identifier token with `__` substituted for `::`:

```text
m::alloc             →   single IDENT `m__alloc`
outer::inner::leaf   →   single IDENT `outer__inner__leaf`
```

`::` is purely a lexer glue for identifier chains and produces no token
on its own. The merge is by spelling: a part may be a type keyword or a
reserved word (`i::x` is the identifier `i__x`).

### 2.4 Keywords

#### 2.4.1 Reserved identifiers

The following identifiers are classified by the lexer. None may be a
variable, parameter, field, or function name except the type keywords,
which may be one where a type stands before the name (`: i i 3`, a
parameter, a field) or after `@`; `: i 5` reads `i` as the type.

| Token | Identifiers | Use |
|---|---|---|
| `TT_TYPE_KW` | `i u f b s v` | single-char type keywords |
| `TT_TYPE_KW` | `i8 i16 i32 i64` | signed fixed-width integers |
| `TT_TYPE_KW` | `u8 u16 u32 u64` | unsigned fixed-width integers (`u8` is `u`) |
| `TT_TYPE_KW` | `f32` | 32-bit float |
| `TT_TYPE_KW` | `v128` | 128-bit SIMD vector (§4.1b) |
| `TT_TYPE_KW` | `v256` | 256-bit SIMD vector (§4.1c) |
| `TT_TYPE_KW` | `v512` | 512-bit SIMD vector (§4.1d) |
| `TT_SIMD` | `simd` | CPU-dispatch prefix on a function (§3.3b) |
| `TT_INLINE` | `inline` | always-inline prefix on a function (§3.3c) |
| `TT_UNSAFE` | `unsafe` | raw-memory prefix (§3.3d) |
| `TT_BOOL` | `T` `F` | boolean literals |
| `TT_SIZEOF` | `Z` | sizeof operator |
| `TT_PUB` | `pub` | visibility prefix (§3.3) |
| `TT_BREAK` | `break` | leave the innermost loop (§5.4.1) |
| `TT_CONTINUE` | `continue` | next iteration of the innermost loop (§5.4.1) |

A parameter may not be named `inout` (§7.2). A function whose name is that
of a method nurlc writes (`say__B`, for `% Say B`), of an instance the
program makes (`same__i64`, for `( same [i] … )`) or begins with `drop__` is
an error, and one named after a function of the runtime or after a C function
a `&` line declares takes its place for the whole program, the standard
library included, so its signature has to be that function's.

#### 2.4.2 Contextual keywords

The following words are recognised only in specific syntactic positions
and remain valid identifier characters elsewhere:

- `in` `inout` `sink` — at the start of a function parameter; control
  the parameter passing convention (§7.2).
- `in` `sync` `nocapture` — at the start of a foreign (`&`) function's
  pointer or string parameter; say what the C function does with the
  argument (§7.2).
- `raw` — the prefix of a function or struct only right before a
  top-level `@` or `:` (§3.3e).
- `v4` — a CPU level only right after `simd` (§3.3b).
- `type` — an associated type in a trait or impl body (§4.9).
- `dyn` — the head of a trait-object construction `( dyn Trait value )`
  (§4.9).

### 2.5 Literals

**Integer literal:** decimal `-?DIGIT+`, hexadecimal `0x` / `0X`
followed by one or more of `0-9 a-f A-F`, or binary `0b` / `0B` followed
by one or more of `0 1`. The leading `-` is part of a decimal literal only
when no whitespace separates it from the first digit; a hexadecimal or
binary literal takes no sign (`- 0 0x10`). A decimal literal is an `i`, or
a `u64` where it is past the largest `i`; one past the largest `u64`, or
below the smallest `i`, is a compile error. A hexadecimal or binary literal
writes the bits of a 64-bit integer (`0xFFFFFFFFFFFFFFFF` is `-1`); more
than 64 of them are an error. A decimal literal of more than one digit does
not start with `0`.

**Float literal:** `-?DIGIT+ '.' DIGIT+ ([eE] [+-]? DIGIT+)?` — a decimal
point is mandatory, with a digit on either side; an exponent is optional.

A number ends at a byte that is no letter, digit, `_` or `.`: the digit
separators (`1_000`), type suffixes (`10u8`), octal numbers (`0o17`) and
bare exponents (`1e3`) of other languages are errors that name the number to
write.

**String literal:** backtick-delimited, `` `...` ``. Four escape
sequences are recognised: `\n` (LF), `\t` (HT), `\r` (CR), `\\`
(backslash). Any other `\X` pair passes through verbatim (`\d` stays as
the two bytes `\` `d`, convenient for regex source). The backtick
itself cannot be escaped — strings cannot contain a literal backtick.
A double quote (`"`) or single quote (`'`) is not a string delimiter
and has no meaning of its own: the compiler refuses it at the quote.

**Boolean literal:** `T` for true, `F` for false. `T` also serves as the
conventional type-variable name in generics: in a function or struct
declared with `[T]`, every `T` is the type variable (§4.8); elsewhere it
is the boolean true.

### 2.6 Operators and punctuation

The lexer recognises the following multi-character operator tokens
(longest match wins; the three-byte forms are matched before their
shorter prefixes):

| Token | Glyph | Notes |
|---|---|---|
| `TT_ELLIPSIS` | `...` | variadic FFI marker |
| `TT_ARROW` | `→` | function return arrow (multi-byte UTF-8) |
| `TT_EQEQ` / `TT_NE` | `==` `!=` | equality |
| `TT_LE` / `TT_GE` | `<=` `>=` | comparison |
| `TT_SHL` / `TT_SHR` | `<<` `>>` | shift |
| `TT_CARETCARET` | `^^` | XOR — two adjacent carets only |
| `TT_QUESTQUEST` | `??` | match |
| `TT_OROR` / `TT_ANDAND` | `\|\|` `&&` | strict-binary logical |

Single-character operator tokens include `+ - * / % < > = ! ? & | ^ ~
\ : ; @ # . $ ( ) { } [ ]`.

**`^` vs `^^`.** A single `^` is the *return* operator. `^^` (two
adjacent carets, with no whitespace between them) is the *XOR*
operator. A stray space, `^ ^`, lexes as two return tokens; this is
almost always a bug and is reported at the use site by the compiler
(§6.3).

## 3. Modules

### 3.1 Top-level declarations

A program is a sequence of top-level declarations followed by EOF. Each
declaration is one of:

| Form | Decl kind |
|---|---|
| ``$ `path` IDENT?`` | import |
| `('pub')? ('unsafe')? & "lib" @ name params → ('sink')? type` | FFI (`unsafe` = only `unsafe` code may call it, §3.3d) |
| `(prefix)* @ name [T]? params → type { body }` | function (prefixes `pub`, `simd`, `inline`, `unsafe`, `raw`, in any order; §3.3–§3.3e) |
| `('pub')? ('raw')? : Name [T]? { fields }` | struct (`raw` seals it, §3.3e) |
| `('pub')? : \| Name { variants }` | enum |
| `('pub')? : ~? type IDENT value` | const / global (§3.4) |
| `('pub')? % Name [T]? (: Super+)? { ... }` | trait (`: Super` = supertraits; body may hold `type Item` assoc-type decls; §4.9) |
| `('pub')? ('unsafe')? % Trait [T]? type { methods }` | impl (body may hold `type Item Concrete` assoc-type bindings; `unsafe` only on `% Send` / `% Sync`, §3.3d) |

There is exactly one entry point, `main`. It takes no parameters (the
command line is read with `nurl_argv_count` and `nurl_argv_get`, or
`stdlib/std/args.nu`) and returns either `i` — the
value becomes the process exit code, truncated to 32 bits — or `v`, in
which case the process exits `0`.

### 3.2 `$`-imports

A ``$ `path` `` declaration inline-compiles the `.nu` file at `path` into
the current module.

A path that names the standard library, `stdlib/…`, resolves in the
**selected library** and nowhere else. That is `stdlib/` under
`$NURL_STDLIB`, or under the working directory when `$NURL_STDLIB` is not
set. The drivers (`nurl.sh`, `nurl.bat`, the installed shims) set it to
their own toolchain. Only files of that tree are the library: they may use
raw memory, and `--unsafe-report` leaves them out. A `stdlib/` directory a
package keeps beside a file is the package's own code. A
library import never reaches it, and it is held to every rule. One in the
working directory that is not the selected library may not be used: a file
read from it stops the compile, since its name would read as the library's.

Any other path is tried relative to the **importing file's** directory
first, then the compiler's current working directory, then
`$NURL_STDLIB`; a path without the `.nu` suffix is retried with it
after all three miss. A package's source therefore imports a sibling as
`name.nu` — which resolves whether the package is built from its own
root or installed under a consumer's `deps/<pkg>/` — never as
`src/name.nu`, which only the package root's working directory finds
(`tools/check_package_imports.sh` refuses it).

A compilation may be **confined** to a set of directories — `nurlc
--import-root=DIR` (repeatable) or `NURL_IMPORT_ROOTS` (`:`-separated;
the flag wins). An import whose canonical path (every symlink and `..`
resolved) lies outside every root is reported exactly as a missing file,
so the diagnostic does not reveal which paths exist. Without either, any
readable file may be imported. A server that compiles untrusted source
sets the roots to its toolchain tree and the build's own directory.

The same path is imported **at most once** per compilation. Dedup keys on
the `realpath(3)`-canonical file path (falling back to the normalised path
string when `realpath` fails), so the same file reached through different
symlink chains compiles only once.

Without an alias, all top-level names from the imported file land in the
global namespace unchanged:

```nurl
$ `stdlib/core/string.nu`
```

With an alias, a module of the program's own has names of its own: every
top-level `@`-function, struct/enum type (a generic struct included:
`( geo::Pair i )`), enum variant, and global of any type defined in the
imported file is renamed to `alias__name` by a pre-tokenisation source
rewrite; internal cross-calls inside the imported file are rewritten to
match. The renamed names are reached from the importer via `alias::name`,
which the lexer fuses into the same single identifier:

```nurl ignore="shapes.nu is a file of the reader's"
$ `shapes.nu` geo                 // declares `Point` and `make_point`

@ main → i {
    : geo::Point p ( geo::make_point 3 4 )   // geo__Point, geo__make_point
    ^ - . p x 3
}
```

A module of the standard library keeps its names under an alias, which is a
second spelling of them:

```nurl
$ `stdlib/core/mem.nu` m

unsafe @ scratch → v {
    : *u p ( m::alloc [u] 16 )    // `alloc`
    ( nurl_free # s p )
}
```

The rules for threads, shared handles and views know the library's types and
functions by name (`docs/MEMORY.md`), so an alias changes nothing about a
program's meaning or safety. A program that imports a library module, with an
alias or without, declares no type or function that clashes with a name of
that module.

FFI declarations (`& "lib" @ name …`) and trait/impl methods are
intentionally **not** renamed — FFI symbols resolve at the linker by
literal C-ABI name, and trait dispatch is mangled by impl-target type.
Neither are struct **field** names renamed: a field is part of its struct's
layout, not a name of the module, so the importer reads it with its own
spelling (`. p x`) even where the module also declares a function `x`.

A module has one set of names per compilation: it is compiled once, under
the spelling of its first import. A later import of the same file under
another alias — in the same file or in another one — is a second spelling
of that one module: in the importing file, `n::name` is read as the first
spelling's name (`m::name`, or the bare `name` when the first import was
plain), so a library that imports a module as `m` and a program that
imports it plainly share its types and functions. Its names cannot be
bare a second time, though: a plain import of a file already imported
under an alias is refused at the import, naming the earlier spelling —
import it under that alias there too, or put the plain import first.

Functions and types share one namespace at file scope: a function and a
struct, generic struct or enum of the same name are refused at the later
of the two declarations (a call `( Pt 4 )` would read as the type). So are a
type and an enum's variant of the same name: `Place` alone would be the tag or
the type. A plain
function and a generic one may share a name: `( f [T] … )` calls the generic,
`( f … )` the plain one. Inside a function, the name of a parameter or of a
binding means that value: one that holds a closure is what `( f … )` calls,
whatever function has the name.

The alias stands before each of the module's names with `__` between, and
ends where that `__` starts, so it is held to what keeps the spelling
readable one way: an alias holds no `__` and does not end in `_`
(`geo` and `my_geo` are fine; `my__geo` and `geo_` are refused where they
are written), and it is not the name of a type or trait the program
declares — behind `` $ `bag.nu` Arc `` the module's `Bag` would be
`Arc__Bag`, the spelling of the generic instance `( Arc Bag )` (§4.8). A
type declared after the import may not take the alias's name either; the
pair is reported once, at whichever comes second.

For an executable, NURL source functions have LLVM linkage names in the
reserved `__nurl_fn.` namespace. This prevents a source function such as
`open` from replacing libc's `open`; source lookup, visibility and debug
names still use the NURL name. Calls, trait methods, generated destructors
and split compilation use the same lowering rule. `pub` controls NURL
visibility and does not by itself expose a C symbol.

An explicit FFI declaration preserves its literal symbol even when a NURL
function supplies the implementation. `--keep=name` also preserves that
literal name and retains the function for callers in C. A compilation with
no `main` retains its external function names for separately linked callers;
the executable's generated C `main` entry is unchanged.

### 3.2b `__` file-private functions

A top-level function whose name begins with `__` is **file-scoped**, in
every file, with no opt-in: its definition is mangled with its source
file's id, so two files may each define `__helper` and neither collides
with — nor can shadow — the other. Resolution at a call site, in order:

1. a **local closure binding** of that name;
2. the **current file's own definition** — always, even when other files
   define the same name;
3. a definition in **other files** only — a compile error that names them.
   A helper that files share is named with one underscore (`_name`).

So `__name` is file-private (compiler-enforced), `_name` is
internal-but-shared (duplicate definitions are diagnosed with both
locations), and a bare name is the public surface (gated with `pub`,
§3.3).

### 3.3 `pub` visibility

Any top-level declaration except an import may carry a leading `pub`
prefix to mark it public; `pub` on an import is a diagnostic. Visibility
is per file and opt-in: a source file is **strict** once any of its
`@`-function, struct, enum or global `:` constant declarations carries
`pub`. `pub` on a trait, impl or FFI declaration does not make a file
strict. In a file that is not strict every top-level name is visible from
every file.

In a strict file, every unmarked `@`-function, struct, enum, enum variant
and global `:` constant is private to that file. Naming one from another
file is a compile error:

```text
file:line:col: error: private function 'X' is not visible across files. A
declaration is private to its file unless marked 'pub' — add the prefix at
its definition ('pub @ name ...'). Defined in 'Y'
```

(`private type`, `private global`, … for the other kinds.)

`pub` on a **trait, impl or FFI** declaration is accepted and has no
cross-file effect: a trait method is dispatched by its type-mangled name
(§4.9), so a trait or impl has no name to gate, and an FFI symbol is
resolved by the linker across the whole program. A method inside an impl
body takes no `pub` (it is a diagnostic there).

### 3.3b `simd` CPU dispatch

A **function** declaration may carry a leading `simd` prefix. It asks the
compiler to emit that function twice — once for the baseline ISA and once
for a wider one — and to pick between them at run time. `simd` is accepted
on `@` declarations only; on any other declaration it is a diagnostic.

```nurl
$ `stdlib/core/vec.nu`

unsafe simd @ poly_add * i32 r * i32 a * i32 b i n → v {
    : ~ i k 0
    ~ < k n { = . r k + . a k . b k = k + k 1 }
}
pub simd @ mldsa_sign_mu i level ( Vec u ) mu → ( Vec u ) {
    ^ ( vec_clone [u] mu )    // body elided
}
```

What nurlc emits for `simd @ f`:

| symbol | what it is |
| --- | --- |
| `@f.base` | the body, baseline ISA |
| `@f.x86v3` | the same body, `"target-cpu"="x86-64-v3"` (AVX2 + BMI2 + FMA) |
| `@f` | a dispatcher: one call to `nurl_cpu_x86_v3()`, one branch |

Callers keep calling `f`. The CPU answer is resolved once, by the
first call that asks, and cached; from then on the dispatcher is a load, a
test and a branch.
The binary therefore runs on a CPU without AVX2.

In a marked function with a loop, each `Slice` parameter's facts go to
LLVM ahead of the body: its length is not negative, and all of its
elements can be read. So a loop up to the shorter of two slices needs no
bounds check, and one that reads a second slice only where a test of the
first holds (`& > ( slice_at [f] a k ) x < ( slice_at [f] b k ) y`) is
vectorised.

A dispatcher is an opaque call: a function behind one is not inlined
into its callers. Mark coarse entry points, not their helpers. An
unmarked callee inlined into `@f.x86v3` is compiled with the wide feature
set there (LLVM inlines a baseline callee into a feature-richer caller).

A clone calls the clones of its own level: inside `@f.x86v3` a call to
another marked function, or to `f` itself, is a call to that function's
`.x86v3`, and inside `@f.base` to its `.base`. So the steps of a hot path
can be marked one by one, and the CPU is asked once, at its top. Two
kinds of callee keep their dispatcher: one that uses a hardware crypto
tier or has a `v256` or `v512` in its signature, and, in the `.x86v3` of
a function without a third clone (which a v4 CPU runs too), one that has
one (`simd v4`, below).

Further rules:

- **A marked function is kept whole in one part.** `--split` keeps the
  marked functions — each one's dispatcher, its clones and every
  function they reach — together in one part and splits the rest of the
  module as usual. A group larger than an even share becomes a part of
  its own; one that is nearly the whole module leaves the module
  unsplit.
- **`--g` suppresses cloning.** A `!DISubprogram` may be attached to
  exactly one function, so the clones would produce invalid metadata.
  A debug build gets one copy (and is never split: `--split` cannot be
  combined with `--g`).
- **`--no-cpu-dispatch` turns the prefix off**, emitting each marked
  function once. nurlc emits no `target triple`, so it cannot tell that a
  module is bound for AArch64 or wasm; anything building for a non-x86-64
  target must say so — `--target=aarch64` (the prefix off, the crypto
  tier on the ARMv8 Cryptographic Extension, §4.1b) or this flag — and
  `nurl.sh`, the unikernel scripts and the build API all do. The prefix
  also starts off when nurlc runs natively on a non-x86-64 host (its IR
  is compiled for the host clang runs on; an AArch64 host is
  `--target=aarch64`), and `--cpu-dispatch` turns it back on for an
  x86-64 target built there; a wasm nurlc keeps the native default.
- **A marked function that uses the hardware crypto tier** (§4.1b,
  the `nurl_v128_aes*` / `nurl_v128_clmul_*`
  primitives) — or calls a function that does — cannot have a baseline
  clone: the instructions do not exist there. Its `.base` is compiled
  for the tier (x86-64-v2 + AES-NI + PCLMULQDQ) and gated on it, and its
  `.x86v3` gains `+aes,+pclmul`; the dispatcher picks the wide clone only
  when the CPU has both v3 and the tier. Which clones a marked function
  gets therefore depends on its callees, and a library function is
  compiled only once something refers to it — after its caller — so
  nurlc emits every marked function at the end of the module, when the
  set of tier functions is complete. The test is one call deep on
  purpose: a marked function that only reaches the tier through some
  ordinary function keeps its baseline clone. One that reaches a VAES
  tier (`nurl_v256_*` / `nurl_v512_*` crypto primitives) is emitted
  once, for that tier and gated on it: the tier contains x86-64-v3, so
  there is no second clone to choose. One that reaches the SHA tier
  (`nurl_v128_sha256*`) is cloned the same way for x86-64-v2 + SHA, and
  one that reaches both the AES and the SHA tier for their union, gated
  and dispatched on both.
- **A marked function with a `v256` or `v512` in its signature** takes
  it by pointer in its clones, and its dispatcher — which keeps the
  signature, spills the vectors and is `alwaysinline` — never becomes a
  call the vector crosses by value: a wide vector is one register under
  AVX and two or four without, and the two sides of a call between
  feature sets would disagree on which (§4.1b).

A marked body may branch on `nurl_cpu_x86_v3()` (or `nurl_cpu_x86_v4()`,
below). Inside each clone, a probe whose answer its dispatcher already
knows is a constant (v4 implies v3), so each clone keeps only the path it
can take. A probe the dispatcher does not decide stays a call: a crypto
`.base` clone also runs on a v3 CPU without the tier, and a plain `simd`
`.x86v3` clone on a v4 one. In a module for any other architecture
(AArch64, RISC-V, `--target=`), both probes are the constant 0 in every
function, marked or not.

A generic function may not be marked `simd`: the prefix does not survive
monomorphisation, and nurlc rejects it.

#### `simd v4`: a third clone, for x86-64-v4

`simd v4 @ f` asks for one more clone, `@f.x86v4`, compiled for
x86-64-v4 (AVX-512 F/BW/CD/DQ/VL), and a dispatcher that tries it first:
`nurl_cpu_x86_v4()` (the v3 answer plus the AVX-512 bits and the OS
saving their state; `NURL_CPU_V4=0` takes it away, and so does
`NURL_CPU_V3=0`), then the v3 answer, then the baseline. The body is
the same source. AVX-512VL brings 32 vector registers, a one-instruction
lane rotate (VPROLD) and three-input logic (VPTERNLOG) to 128- and
256-bit vectors, and LLVM keeps to 256-bit vectors in the clone unless
the body uses `v512`.

The level is per function: the third clone is extra code and an extra
dispatch step, so it is asked for where the v4 clone is faster.

`v4` is the only level. Any other word after `simd` (`simd v5 @`) is a
diagnostic that names the valid one, and `v4` is not reserved: it is
the level only right after `simd`. Everything above holds for the third
clone too: it is kept whole with the others by `--split`, and a
crypto-tier body gets the tier's features in it as in its `.x86v3`.

### 3.3c `inline` always-inline

A **function** declaration may carry a leading `inline` prefix. nurlc puts
LLVM's `alwaysinline` on the definition, which makes the inliner skip its
cost model for that callee. `inline` is accepted on `@` declarations
only.

<!-- doctest-prelude
: Interp { *u mem i size }
@ __lshr64 i a i n → i { ^ ? == n 0 a & >> a n - << 1 - 64 n 1 }
-->
```nurl
inline @ mem_load * Interp it i ea i n i signed → i { ^ 0 }    // body elided
pub inline @ lane i v i k → i { ^ & ( __lshr64 v * k 8 ) 255 }
```

On a generic function it is said of every instance
(`inline @ pick [A] ( Vec A ) v i k → A { … }`).

An inlined body is duplicated at every call site. nurlc rejects `inline`
**together with `simd`**: `simd` replaces the function with a
CPU-dispatching stub, the opaque call `inline` asks to remove.

A directly recursive `inline` function is accepted and compiles: LLVM
inlines the non-recursive call sites and leaves the self-call alone.

### 3.3d `unsafe` — the raw-memory boundary

A function or method declaration may carry a leading `unsafe` prefix
(in an `impl` block, `unsafe @ name …`). Only an `unsafe` function may

- read or write through a raw pointer `*T` (`. p field`, `= . p field x`,
  `. p k`), or hand what it points at to an `inout` parameter, which writes
  it (`( f . p field )`);
- cast to a pointer type (`# *T x`, `# s x`) — the null pointer
  `# *T 0` stays safe;
- call a function that takes or hands back a raw pointer (`*T` in a
  parameter or in the result, outside a closure type: `vec_data`,
  `slice_data`, `nurl_str_at`, a program's own `→ *T`);
- build a sealed representation field by field, write any of its fields
  or read its raw fields — a struct that declares a raw-pointer field, a
  library handle (`Slice`, `Vec`, `Box`, …), or a standard-library struct
  with its own `% Drop` (the state behind a handle — `TcpConnImpl`,
  `FileImpl`, `RawBlock`, … — whose destructor hands its fields to raw
  code). Handing a handle field of one (`. key d`, at any depth of a
  field chain, or a binding read out of such a field) to a callee that
  may change it in place — a container mutator, or a function whose
  summary changes or takes that argument (its final summary, the
  library's functions included) — is a write to that field, and so is one
  done through what lends the field: an element, a Slice, a `??` payload,
  a loop's element; so is handing back a Slice of it. A copy of a field is
  the program's own;
- let a raw pointer become a raw string (`s`) without a cast: as a
  result, a binding, an argument, a field, an element or an arm of a join;
- change the bytes of a raw string through a Slice of it (`slice_of_str`),
  wherever that is kept - a struct's field, a `Vec`, an enum's payload, a
  closure's capture: a text is read-only, a literal lies in memory that
  cannot be written. A copy
  (`slice_to_vec`) is the program's own;
- call a raw-memory primitive (`nurl_alloc`, `nurl_free`, `nurl_block_alloc`, `nurl_block_free`, `nurl_realloc`,
  `nurl_peek*` / `nurl_poke*`, `nurl_memcpy`, the vector loads and stores
  `nurl_v128_ld` / `_ldn` / `_st` / `_stn`, `nurl_v256_ld` / `_st`,
  `nurl_v512_ld` / `_st`, …; safe code has `slice_v128`, `slice_put_v128` and
  their like, which check their range), an ownership primitive
  that gives a value up or claims it by hand (`mem_forget`, `mem_take`,
  `mem_put_back`, `vec_put_back`, `mem_drop_range`, `mem_move_drop`), an `rcbox` primitive (`rcbox_new`, `rcbox_zero`,
  `rcbox_share`, `rcbox_release`, `rcbox_ptr`), an `Arc` held as a
  plain word (`arc_into_word`, `arc_from_word`, `arc_word_share`), an
  `Arc`'s payload replaced in place (`arc_set`: the payload is frozen
  once made, docs/MEMORY.md §6.5) or a C
  primitive that reads or writes as far as its caller says, takes a
  `FILE*` or a format string (`memmem`, `fwrite`, `fopen`, `printf`, …:
  the builtins marked raw in `stdlib/core/builtins.nu`);
- call a standard-library function declared `raw` (§3.3e). (One whose
  name begins with `__` is private to its file, §3.2b: no program calls
  it.) Every other library
  function is safe for every argument a program can pass — a short or
  empty buffer, a negative or huge offset, a count whose sum with an
  offset wraps — so a helper shared between library files that needs
  its operands sized or its offsets checked by the caller (x25519.nu's
  field limbs, the recycling stash) is `raw`, and a struct whose fields
  carry such an invariant is a `raw` struct;
- call a foreign (`&`) function declared outside the standard library;
- pass a runtime handle as a plain integer: a standard-library function
  or foreign function that takes the address of the runtime's own record
  for a socket, a process or a stream as an `i` (`tcp_conn_view`,
  `tcp_conn_adopt`, `tls_attach*`, `tls_accept*`, the `nurl_tcp_*`,
  `nurl_udp_*`, `nurl_proc_*` builtins, the library's raw symbol table
  `nurl_sym_*`) — a number that is not a live handle is memory the program
  does not own. The library declares such a
  foreign function `unsafe & …`; a program reaches the same operations
  through the handle types (`TcpConn`, `UdpSocket`, `ProcChild`, and
  `tcp_starttls`, `tls_accept_conn` for a TLS upgrade);
- pass a C stream as a string: `file_raw` hands a `File`'s `FILE*` out as
  an `s`, and `file_from_raw` takes any `s` as one and closes it when the
  `File` goes (a program opens a `File` and asks `file_is_open`);
- touch a device by physical address: call a function of the unikernel
  HAL (`mmio_*`, `virtio_*`, `virtq_desc_set`, …) that takes a device or
  buffer address as an `i`, since any number reaches any memory through
  it; a driver marks the functions that do it `unsafe`;
- read or write a mutable global that owns something, or one of a struct
  or an option, which no atomic covers (§3.4); hand a mutable `s` global a
  string to own (in safe code it holds literals, and text that changes at
  run time lives in a `( Locked String )` set at start); or take a
  global's address with `mem_addr`.

A string (`s`) in safe code is therefore NUL-terminated or null: nothing
safe can turn a raw pointer into one. A null string reads as the empty
string at every string primitive (`nurl_println`, `strlen`,
`string_from`, …). A raw string held by a struct, an option, an enum, a
slice or a container is a view: a fresh one is stored as a `String`, or
bound first and stored as a view of the binding (docs/MEMORY.md §2.13).

```nurl
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

// The rest of the program sees a safe function: it takes a String and
// returns an owned Vec, and nothing raw escapes.
unsafe @ bytes_of String s → ( Vec u8 ) {
    : ( Vec u8 ) out ( vec_with_cap [u8] ( string_len s ) )
    : *u8 p # *u8 ( string_data s )
    : ~ i k 0
    ~ < k ( string_len s ) { ( vec_push [u8] out . p k ) = k + k 1 }
    ^ out
}
```

`unsafe` is a promise the compiler cannot check: the function's author
vouches that its body is memory-safe and leak-free for every caller, the
way the standard library vouches for its own raw code. Calling an
`unsafe` function needs no marking. The rest of the program is held to
the ownership rules (§9); the guarantee this gives a program with no
`unsafe` function of its own is stated in
[docs/MEMORY.md §6.2](MEMORY.md).

The same word marks the one assertion about a type the compiler takes on
trust. `% Send T { }` and `% Sync T { }` stop the
thread-safety derivation at `T` — nothing inside it is examined — so
outside the standard library they are written `unsafe % Send T { }` /
`unsafe % Sync T { }`; without the prefix they are an error. The markers
that only add checks (`% NotSend`, `% NotSync`, `% Frozen`) and
`% Resource` are ordinary safe code (docs/MEMORY.md §3).

`nurlc --unsafe-report` lists what a program asks to be trusted outside
the standard library — its `unsafe` and `raw` functions, its `unsafe % Send` /
`unsafe % Sync` assertions and the `in` / `sync` / `nocapture` claims of
its foreign declarations (§7.2), one `file:line` each — the whole
surface a reviewer has to trust.

An `unsafe` whose body does none of the above guards nothing, and turns the
ownership rules off for all of it: nurlc warns about it, at the function's
declaration. Calling another `unsafe` function is no use of the word. A
generic is judged by all its instances. A `raw` function (§3.3e), a drop hook
(its `unsafe` seals the handle) and the code of a dependency (`deps/`) are not
judged.
nurlc warns about an `unsafe &` outside the standard library, too: only
`unsafe` code may call a foreign function declared there, whatever stands
before its `&`. Before a type, a constant, a global or an import the word is an
error.

`String`, `Vec`, `HashMap`, `Box` / `Rc` / `Arc`, channels and structs
of them release themselves; ordinary code needs no `unsafe`.

### 3.3e `raw` — a contract the caller keeps

An `unsafe` function promises that it is safe for every caller. Some
functions cannot promise that: what makes the call sound is something
only the caller knows — that an address is live device memory, that a
count fits the buffer behind a pointer, that kernel source it compiles
and runs is sound. Such a function is declared `raw`:

```nurl
$ `stdlib/core/vec.nu`

// requires: n <= vec_len v
raw @ sum_first ( Vec i ) v i n → i {
    : *i p ( vec_data [i] v )
    : ~ i s 0
    : ~ i k 0
    ~ < k n { = s + s . p k = k + k 1 }
    ^ s
}
```

Its body may use raw memory, as an `unsafe` one's may, and only an
`unsafe` (or `raw`) function may call it — the caller is the one that
vouches. That is the rule a foreign function already follows when the
standard library declares it `unsafe & …`; `raw @` gives it to a NURL
function. The place a contract is established — the function that
allocated the buffer, checked the sizes, wrote the kernel — is then the
`unsafe` one, and everything above it stays safe.

`raw` before a struct seals it: `raw : DevBuf { i addr i n }` says that
the fields carry an invariant the code managing them relies on (here,
that `addr` holds `n` elements), so a literal of it and a write to one of
its fields are raw memory, as they are for a struct with a raw-pointer
field. Reading a plain field is not.

`raw` is not a reserved word: it is the prefix only right before a
top-level `@` or `:`, and anywhere else it is an ordinary identifier (a
field, a binding, a constant). An import's alias is never a `raw` that
an `@` or a `:` follows. It is refused on an `impl` method — a trait method can be
called through a `dyn` value, where no caller can be checked — and on a
const, an enum and a generic struct.

### 3.4 Constants and globals

A `: type IDENT value` declaration at top level binds a constant (or, with
`: ~`, a mutable global). The `value` is a single literal, a constant
integer expression, `0` for the zero value of a struct, an option or an
owning type, `( f )` for a global set at start (all below), or
`( pkg_version )` (§6.5). The type of a global cannot be a `*T`, a `[T`
or a `!T E`.

An **integer-typed** const (`i` / `u` / a sized integer, not `b`) may
instead take a **compile-time-foldable prefix expression** over integer
literals and integer constants, using the operators
`+ - * / << >> & | ^^` (not `%`, which is the trait/impl sigil at top
level). The expression is folded to a single value at compile time. It is
computed in `i`: a result past what an `i` holds, a division by 0, a shift
outside 0..63 and a value the declared type does not hold are errors.

A constant may be used above its declaration, in a function and in another
constant's expression, as a function and an enum's variant may: the order of
declarations and of imports means nothing to it. One that needs its own value
is an error. A mutable global and one set at start are declared above their
uses.

```nurl
: i SECS_PER_DAY * * 60 60 24            // 86400
: i PAGE        << 1 12                  // 4096
: i CHUNK       * PAGE 16                // 65536
: i INT_MIN     - -9223372036854775807 1 // two's-complement min
```

A mutable global (`: ~ type Name value`) may be reassigned at runtime
with `= Name expr` (§5.2). Every thread can reach it, so how it is read
and written depends on its type:

- A **scalar** global — an integer, a bool, a float or a `s` — is read and written with relaxed (monotonic) atomic
  accesses. Threads that race on it see whole values, never torn ones;
  nothing else is ordered by it (use a `Mutex`, a `Channel` or a
  `( Locked T )` for that). On x86-64 and AArch64 these are the same load
  and store instructions as plain ones.
- A `s` global holds **literals** in safe code: an assignment that would
  hand it a string to own (`= g ( nurl_str_cat a b )`) is rejected,
  because the next assignment frees what it owns while another thread may
  be reading it. Text that changes at run time belongs in a
  `( Locked String )` global set at start (below).
- A global of a **struct or an option** of plain values is more than one
  word, which no atomic covers: only an `unsafe` function (§3.3d) reads or
  writes it, as for a global that owns something.

A mutable global may also have a type that owns something — a `String`, a
`Vec`, a struct of them, an option `?T`, a closure, a library handle — with
the initialiser `0`. It starts as that type's zero value (which drops as
nothing) and owns what it holds: an assignment to it or to one of its
fields drops what it replaces, and a read borrows (docs/MEMORY.md §1,
Module globals). Every thread can reach it, so only an `unsafe` function
(§3.3d) reads or writes it. An immutable global (no `~`) never changes,
so it may not start as `0` where zero bytes are not a value of its type
(a `Vec`, a `String`, a closure, a library handle, a struct holding one).

<!-- doctest-prelude
: Model { ( Vec f ) weights }
-->
```nurl
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: ~ ( Vec String ) g_names 0
: ~ ?Model g_model 0          // F until a model is loaded
unsafe @ model_drop → v { = g_model @ ?Model { F } }
```

A global **set at start** holds program-wide state that safe code reads
from any thread. Its initialiser is a function of no arguments in
parentheses, run once before `main` (and before any thread exists); its
type must synchronise itself — the standard library's `( Locked T )`,
`( Arc T )`, `( Channel T )`, `( FiberLocal T )`, `Mutex`, `Cond`, `Semaphore` or
`Metric` — and nothing assigns it afterwards. Every thread reads the one value, so what it holds
is held to what a thread may share: the value of a `Locked` or a `Channel`
is Send, the payload of an `Arc` is Sync (`( Locked ( Rc i ) )` is
refused, with what the type reaches). A read borrows the handle; binding
it, storing it or returning it clones the handle, so the global itself is
never moved or dropped.

<!-- doctest-prelude
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
: Registry { ( Vec String ) names }
@ registry_new → Registry { ^ @ Registry { ( vec_new [String] ) } }
@ registry_add inout Registry r s name → v { ( vec_push [String] . r names ( string_from name ) ) }
-->
```nurl
$ `stdlib/std/thread.nu`

@ make_registry → ( Locked Registry ) { ^ ( locked_new [Registry] ( registry_new ) ) }
: ( Locked Registry ) g_registry ( make_registry )

@ register s name → v {            // safe: the Locked holds the lock
    : ~ Registry r ( locked_take [Registry] g_registry )
    ( registry_add r name )
    ( locked_restore [Registry] g_registry r )
}
```

`( mem_addr g )` (`unsafe`) is a `*T` to the mutable global `g` of type
`T` — a struct global's fields reached through a pointer, or an address a
foreign function or an atomic operation writes through. Given an `inout`
parameter it is the caller's place, valid for the call.

`( mem_offset_of [S] f )` is the byte offset of field `f` in the struct
`S`, an `i64`, by `S`'s layout: where LLVM places the field, its alignment
included, as `Z` gives `S`'s size. A raw routine that reaches a field
through an address adds it rather than a number written by hand: the
standard library's handles find their payload this way, after a header
of 8, 16 or 24 bytes rounded up to the payload's alignment.

## 4. Types

NURL is statically and strongly typed with inference at let-bindings.
An integer's or a float's width converts implicitly at a binding, an
assignment, an argument and a field or element of a literal; at a return
and between the two operands of an operator it takes an explicit cast
(`#`). An integer's sign converts implicitly at all of them. An integer
and a float never convert into each other without a cast.

### 4.1 Base types

| NURL | LLVM | Meaning |
|---|---|---|
| `v` | `void` | unit (no value): what a function gives back that gives nothing, or the good side of `!v E`; no binding, parameter, field, option or slice holds a `v` |
| `i` | `i64` | signed 64-bit integer |
| `u` | `i8` | unsigned 8-bit byte |
| `f` | `double` | 64-bit IEEE 754 float |
| `b` | `i1` | boolean |
| `s` | `i8*` | UTF-8 string (NUL-terminated C string) |
| `i8` `i16` `i32` `i64` | `i8` `i16` `i32` `i64` | signed sized integers |
| `u16` `u32` `u64` | `i16` `i32` `i64` | unsigned sized integers |
| `f32` | `float` | 32-bit float |
| `v128` | `<4 x i32>` | 128-bit SIMD vector — see §4.1b |
| `v256` | `<4 x i64>` | 256-bit SIMD vector — see §4.1c |
| `v512` | `<8 x i64>` | 512-bit SIMD vector — see §4.1d |

The unsigned variants share LLVM types with their signed counterparts;
the compiler tracks signedness in a side-channel and selects `udiv` /
`urem` / `lshr` / `icmp u*` op families when either operand is unsigned.
Bitwise `&` / `|` / `^^` are sign-agnostic.

Variadic FFI calls auto-promote `f32 → double` via `fpext` and narrow
integers (`i1` / `i8` / `i16`, sign-aware) → `i32` via `sext` / `zext`
per ISO C §6.5.2.2.

`s` (a raw `i8*` C-string) and the stdlib `String` (a managed,
length-headered string, LLVM `%String`) are **distinct types** despite
both being pointer-shaped. They are ABI-compatible enough that a call
passing one where the other is declared would assemble and link, but
reinterpreting one representation as the other is silent
wild-pointer UB — so the compiler **rejects it at the call site**
(in either direction). Convert explicitly: `string_data` (`String → s`)
or `string_from` (`s → String`).

More generally, the call-site argument check rejects the silent-coercion
classes: a pointer-vs-value mismatch
(`*T` where a `T` value is declared, or vice versa), the `String`/`s`
confusion above, **passing one named struct value where a different
named struct is declared** (`%A` vs `%B` by value — clang would otherwise
coerce the call and reinterpret the foreign struct's leading fields),
and **a closure whose signature differs from the declared `(@ …)`
parameter type** (the callee invokes it with the declared signature, so
every argument would be a reinterpreted bit pattern).

**Scalar arguments follow the binding law at every call boundary** —
positional, named (`name:` kwargs, including spliced default values),
FFI, and generic instantiations (checked after tparam substitution):

- integer **widths coerce** (a bare literal is `i64`, so a `u8`
  parameter accepts `( f 3 )`; `trunc`/`sext`/`zext` are emitted so the
  call signature matches the callee — an `i1` always zero-extends,
  `T` is `1`, never `-1`);
- a **literal has to fit**: a number written where a type goes that does
  not hold it (`( f 300 )` for a `u8`, `: u x -1`, `: i8 x 200`) is
  rejected, at every boundary of this section. A hexadecimal or binary
  literal may write the bits of a signed type (`: i8 x 0xFF` is -1). A cast
  (`# u 300`) keeps the low bits. After `^` a literal the declared
  result type holds is one of that type;
- **float widths coerce** (`f32` ↔ `f` via `fpext`/`fptrunc`);
- **float ↔ integer never coerces** — rejected in both directions;
- a **bool widens** into an integer parameter (lossless), but a wider
  integer into a `b` parameter is **rejected** (write `!= n 0`): a
  parameter is a contract, like a return type. Kept in a `b` anywhere else —
  a binding, an assignment, a field, an element, a payload, a cast `# b n`
  — an integer is `!= n 0`, as a condition reads it; of the literals, only
  `0` and `1` are flags;
- an **`inout` argument must match the declared parameter type
  exactly** — it is passed by address, so no register coercion is
  possible and a width/float clash would make the callee write its own
  type's bytes into the caller's differently-typed slot.

The same never-legal clashes are rejected at the other type boundaries:
returning the wrong type from a function (`^ b` of type `B` from a `→ A`
function — the float/pointer/struct dual of the argument check; float
*widths* must also match exactly at a return, like integer widths),
**struct-literal fields** — `@ A { 3.5 }` into an `i` field, a pointer
value into a scalar field, or more field values than the struct declares
— and **slice-literal elements** (`[ i | 1 2.5 ]` is rejected; widths
coerce, float↔int and pointer↔scalar never do). Omitting trailing
struct-literal fields stays legal (they zero-initialise) when zero is a
value of the field's type — a number, a flag, an option (`F`), a raw
string or pointer (null), or a struct, array or enum of those. A
`String`, a `Vec`, a library handle (`Rc`, `Arc`, `HashMap`, a module's
own handle) or a closure has no zero value — it needs its control
block, its shared block or its code — so outside `unsafe` such a field
(or a struct holding one) must be given. The same holds for an enum
literal's payloads, for the value an option or result literal's tag
names (`@ ?( Vec i ) { T }` gives none), for a bare variant used as a
value (its payloads must be plain numbers or flags), for the
zero-filling constructors (`vec_zeroed`, `vec_resize_zeroed`,
`box_zero`, `rc_zero`, `arc_zero`), and for a number used where a
`String`, a `Vec` or a library handle is expected (`: ( Vec i ) v 0`, a
`0` argument): none of them makes one outside `unsafe`. Integer
width / signedness narrowing into sized or unsigned fields is a legal
coercion. An integer never converts into a pointer type implicitly —
not into a field, a binding, an assignment, or a return value; the
explicit cast `# *T expr` converts intentionally, and `# *T 0` is the
null pointer.

Those classes are named cases, not the whole rule. At every value
boundary — a return, and every argument path — after the coercions
above (integer and float widths, the enum wrap, the FFI NULL/handle
`inttoptr` bridge), the value's lowered LLVM type must **equal** the
declared one, any pointer beside any pointer excepted. Any other pair is
a diagnostic. This covers option, result, slice and closure values
beside scalars, pointers and named structs, a `void` expression used as
an argument, and an FFI pointer passed where an integer parameter is
declared (write `# i x` to mean the address; `( free 0 )` and
handle-to-pointer stay legal). It applies on every call path: direct
calls, generic instantiations, trait-method dispatch, closure and
fn-pointer invocations, and `%Trait` dynamic dispatch. A closure
returned where its own *result* type is declared is the `^ f( r )`
C-style-call typo, and the diagnostic names the parenthesised prefix
form to write instead.

A **condition** (`?` / `~`) must be `b` or an integer (tested non-zero).
A float, pointer/string, enum, or aggregate condition is rejected with
the comparison to write instead — none of them has a truth value.
Likewise `# b` of a float is rejected (an `i1` holds
only 0 or 1, so the conversion is poison for any other value — write
the comparison).

### 4.1b `v128` — the SIMD lane type

`v128` is one 128-bit vector register. It behaves like any other
by-value scalar type — a `:` binding holds one, a parameter passes one
in a vector register, `^` returns one, and it owns nothing, so auto-drop
never touches it — but it has no operators. Every operation on it is a
`nurl_v128_*` primitive, whose name says the lane width it operates on.

128-bit vectors are baseline on x86-64 (SSE2) and AArch64 (NEON), so a
`v128` kernel needs no CPU probe and no fallback path. A wasm32 module
built with `simd128` (`-msimd128`) keeps it in vector registers; the
toolchain's wasm pipeline (wasmbuilder, `/build_wasm`) does not enable
`simd128` by default, and a module without it, like a target with no
vector unit, runs the kernel as scalar code.

`nurl_simd128_native()`, a C runtime function (declared with `&` where
it is used), returns 0 on a wasm32 build without `simd128` and 1
everywhere else; the wasm pipeline folds the call to 0, so a kernel it
guards drops out of the module.

One type carries every lane width: `<4 x i32>` is the carrier, and each
primitive bitcasts to the lanes it operates on (a bitcast between
same-width vector types generates no code).

The primitives, all defined in the compiler's preamble as
`linkonce_odr alwaysinline` so none is a call (most are one machine
instruction; a rotate or a byte reversal is several on baseline SSE2):

| Group | Primitives |
|---|---|
| load / store | `nurl_v128_ld(*u) → v128`, `nurl_v128_st(*u, v128)` — unaligned |
| partial load / store | `nurl_v128_ldn(*u, n) → v128` — the first `n` bytes (0–16), zero-padded; `nurl_v128_stn(*u, n, v128)` — the first `n` bytes of the vector. Neither touches a byte past `n` (two overlapping 8-, 4- or 1-byte accesses, no loop, no `memcpy` call) — a message's short last block |
| prefetch | `nurl_prefetch(*u)` — bring the cache line at an address near, for a load to come. A hint: it reads nothing and traps on no address |
| construct | `nurl_v128_zero`, `_set32(a b c d)`, `_set64(a b)`, `_bcast32(x)`, `_bcast16(x)`, `_bcast8(x)` |
| extract | `nurl_v128_get32(v, i) → u64`, `_get64(v, i) → u64` |
| bitwise | `nurl_v128_xor`, `_and`, `_or`, `_andnot(a, b)` (the bits of b that a lacks) |
| lane arithmetic | `nurl_v128_add8`, `_sub8`, `_add16`, `_sub16`, `_mul16` (the low half), `_add32`, `_sub32`, `_add64`, `_mul32u` |
| saturating bytes | `nurl_v128_adds8u`, `_subs8u` — unsigned, held to 0 and 255; `_avg8u` = (a + b + 1) >> 1 |
| least and most | `nurl_v128_min8u`, `_max8u` (unsigned), `_min16`, `_max16` (signed) |
| multiply and add | `nurl_v128_madd16(a, b)` — the products of the signed 16-bit lanes, each two neighbours added: four 32-bit lanes |
| lane compare | `nurl_v128_eq8`, `_eq16`, `_eq32`, `_gt16`, `_gt32` (signed) — lanes of all ones or all zeros |
| narrowing | `nurl_v128_packus16(a, b)` — sixteen signed 16-bit lanes held to a byte's 0 to 255; `_packs32(a, b)` — eight signed 32-bit lanes held to 16 signed bits. `a` is the low half |
| shift / rotate | `nurl_v128_rotl32(v, n)`, `_shl64(v, n)`, `_shr64(v, n)`; `_shl16`, `_shr16`, `_sra16`, `_shl32`, `_shr32`, `_sra32` — one count for all lanes, `sra` keeps the sign |
| lane permute | `nurl_v128_rotlanes1/2/3(v)`; `nurl_v128_alignr4(hi, lo)` = (lo₁, lo₂, lo₃, hi₀) — the pair shifted down one lane (`palignr` by 4) |
| lane interleave | `nurl_v128_unpacklo8(a, b)`, `_unpackhi8`, `_unpacklo16`, `_unpackhi16`, `_unpacklo32`, `_unpackhi32`, `_unpacklo64`, `_unpackhi64` — zip the low or high halves of two vectors at 8-, 16-, 32- or 64-bit granularity; with a zero vector they widen, and four of the 32-bit ones transpose a 4×4 block of words |
| byte shuffle | `nurl_v128_shuffle8(a, n)` — byte *k* of the result is byte `n[k] & 15` of `a`: any order for a constant `n`, a table of sixteen entries for a computed one. One instruction from x86-64-v2 on (so in the clones of a `simd` function, §3.3b) and on AArch64; on baseline x86-64 a computed `n` goes byte by byte |
| byte compare | `nurl_v128_eqmask8(a, b) → u64`, `_ltmask8(a, b) → u64` (unsigned), `_sltmask8(a, b) → u64` (signed: bytes 0x80 and up are negative) — 16-bit bitmask |
| case folding | `nurl_v128_lower8(v)` — ASCII `A`–`Z` only |
| byte order | `nurl_v128_bswap128(v)` — reverse the sixteen bytes (GHASH's and every big-endian counter's block order); `nurl_v128_bswap32(v)` — reverse each lane's four (SHA-2's big-endian words) |

Lane indices are masked into range and shift counts are masked to the
lane width, so no primitive has undefined behaviour on an input the
language cannot reject at compile time.

`_eqmask8` returns sixteen byte comparisons as a 16-bit integer whose
bit *k* answers for byte *k*; with `nurl_ctz` it finds the first match.
`stdlib/std/simd.nu` builds the standard library's byte scanners on it.

Safe code reaches memory through views (`stdlib/core/slice.nu`), one
bounds check for each call however much it loads:

| | |
|---|---|
| `( slice_v128 s off )`, `_low8`, `_low4` | sixteen bytes from byte `off` on, or eight or four in the low lanes and zeros above |
| `( slice_v128_i16 s i )`, `( slice_v128_i32 s i )` | eight or four elements from element `i` on |
| `( slice_v128x4 s off stride )`, `_low8`, `_low4` → `V128x4` | the same at `off`, `off + stride`, `off + 2 · stride` and `off + 3 · stride`: four rows of a picture or a matrix; `_u64` counts elements of eight bytes, two a row |
| `( slice_put_v256_u64 s i x )` | four elements of eight bytes from element `i` on |
| `( slice_v256 s off )` → `v256`, `( slice_v256x4 s off stride )` → `V256x4` | thirty-two bytes (§4.1c), and four rows of them |
| `( slice_put_v128 s off x )` and so on | the stores |
| `( slice_prefetch s off )` | the hint; no check, for an offset outside the view does no harm |

What does not lie in the view as a whole panics before any of it is
read or written. Several loads near each other cost one check when they
go through a `slice_window` of constant length: the offsets inside it are
compared at compile time.

**The hardware crypto tier** — AES rounds and carry-less
multiplication:

| Primitive | Value (Intel's semantics) |
|---|---|
| `nurl_v128_aesenc(a, k)` | one AES round: MixColumns(SubBytes(ShiftRows(a))) ^ k |
| `nurl_v128_aesenclast(a, k)` | the last round, without MixColumns |
| `nurl_v128_aesdec(a, k)`, `_aesdeclast(a, k)` | the equivalent inverse rounds |
| `nurl_v128_aesimc(a)` | InvMixColumns — encryption round keys into decryption ones |
| `nurl_v128_clmul_ll/_hl/_lh/_hh(a, b)` | 128-bit carry-less product of a's low or high 64 bits and b's (PCLMULQDQ's immediate, spelled as four primitives because an instruction immediate must be a literal) |
| `nurl_cpu_has_aes() → b` | does this CPU have the tier |

These are not baseline: an x86-64 CPU without AES-NI is a legal target.
nurlc enforces this contract:

- A function whose body uses one is compiled for the **crypto tier** —
  x86-64-v2 plus AES-NI and PCLMULQDQ — and its entry is **gated** on
  the runtime's CPUID answer: on a CPU without the tier the call panics
  (recoverably, like any panic) before the first AES instruction could
  raise SIGILL. The gate is a `readnone` call and a branch.
- A tier function is never `alwaysinline` — LLVM would inline it into a
  caller compiled without the tier. It is emitted `noinline`; one with a
  v128 signature or declared `inline @` also gets an ungated
  `alwaysinline` copy (`@f.tier`, `linkonce_odr`) that every tier
  function's own calls are pointed at: inside the tier helpers inline
  unconditionally, outside it a call stays a gated call.
- A `simd @` function that uses a tier primitive, or calls a function
  that does, has its clones built for the tier (§3.3b).
- A program chooses its path **before** calling into the tier:
  `nurl_cpu_has_aes()` is the question, and a function that uses a
  primitive requires the tier however it is reached. A function that
  only *calls* a tier function stays baseline (the tier does not
  propagate up the call graph), so `? ( nurl_cpu_has_aes ) { hw } { sw }`
  in ordinary code is the shape a software fallback takes.
- **On AArch64** (`--target=aarch64`, and the default of a nurlc running
  on an AArch64 host) the same primitives lower to the ARMv8
  Cryptographic Extension: the tier is `+aes` (AESE / AESD / AESMC /
  AESIMC and PMULL / PMULL2), asked of the OS (`getauxval` HWCAP_AES and
  HWCAP_PMULL on Linux, `hw.optional.arm.FEAT_AES` on macOS — every
  Apple Silicon and Graviton CPU has it) or of `ID_AA64ISAR0_EL1` on a
  freestanding target. ARM splits a round differently from Intel — AESE
  is the key XOR then SubBytes and ShiftRows, AESMC the MixColumns — so
  `aesenc a k` is `AESMC(AESE(a, 0)) ^ k`, `aesenclast` drops the AESMC,
  and the inverse rounds are AESD / AESIMC the same way; inlined into a
  chain of rounds each `^ k` folds into the next AESE's key, which is
  the native ARM sequence. There are no `simd` clones on AArch64; a
  `simd @` function that reaches the tier is emitted once, for it. The
  wide tiers are x86-only: their primitives are stubs there and
  `nurl_cpu_has_vaes` is false.
- Under `--no-cpu-dispatch` (any other target: RISC-V, wasm, a
  freestanding build that names none) there is no tier:
  `nurl_cpu_has_aes` is a constant false and each primitive is a stub
  that panics if reached anyway.

**Two wider tiers** hold the same operations on the wider lane types,
every 128-bit lane an independent block — VAES and VPCLMULQDQ, which
Ice Lake / Zen 3 and later CPUs have:

| Tier | Primitives | Feature set | Question |
|---|---|---|---|
| AES (1) | `nurl_v128_aes*`, `nurl_v128_clmul_*` | x86-64-v2 + AES-NI + PCLMULQDQ | `nurl_cpu_has_aes()` |
| VAES (2) | `nurl_v256_aesenc`, `_aesenclast`, `_aesdec`, `_aesdeclast`, `nurl_v256_clmul_ll/_hl/_lh/_hh` | x86-64-v3 + AES + PCLMUL + VAES + VPCLMULQDQ | `nurl_cpu_has_vaes()` |
| AVX-512 VAES (3) | the same as `nurl_v512_*` (§4.1d) | x86-64-v4 + the VAES tier's | `nurl_cpu_has_vaes512()` |
| SHA | `nurl_v128_sha256rnds2(cdgh, abef, wk)`, `_sha256msg1(a, b)`, `_sha256msg2(a, b)` | x86-64-v2 + SHA | `nurl_cpu_has_sha()` |
| SHA (AArch64) | `nurl_v128_sha256h(abcd, efgh, wk)`, `_sha256h2(efgh, abcd, wk)`, `_sha256su0(w0, w1)`, `_sha256su1(x, w2, w3)` | NEON + FEAT_SHA256 | `nurl_cpu_has_sha_arm()` |
| IFMA | `nurl_v256_madd52lo(acc, a, b)`, `_madd52hi(acc, a, b)` | x86-64-v4 + AVX-512 IFMA | `nurl_cpu_has_ifma()` |

`clmul_XY` picks the halves within each lane, as the `v128` form does
within its one; there is no wide `aesimc` (the instruction has none —
run the key schedule's InvMixColumns on `v128`). Each tier contains the
ones before it, and the contract above holds tier by tier: a function
is compiled for the highest tier whose primitive it uses and gated on
it; a tier helper's `.tier` copy is what code of that tier or a higher
one calls (never a lower one, which would put the instruction in a
function compiled without it); a `simd @` function that reaches a VAES
tier is emitted once, for that tier — it contains x86-64-v3, so there
is no clone left to choose between. `NURL_CPU_VAES=0` and
`NURL_CPU_VAES512=0` take a tier away at run time, as `NURL_CPU_AES=0`
does.

**The SHA tier** is the x86 SHA extensions, with Intel's semantics:
`sha256rnds2(cdgh, abef, wk)` runs two SHA-256 rounds on the state
halves (A, B, E, F) and (C, D, G, H) — each vector's lanes 3…0 in that
order — with the two rounds' W + K in lanes 0 and 1 of `wk`, and returns
the new (A, B, E, F), the old one becoming the next call's (C, D, G, H);
`sha256msg1` and `sha256msg2` are the σ0 and σ1 halves of the message
schedule for four words. It is **not** on the AES chain — Haswell to
Cascade Lake have AES-NI without SHA, Goldmont SHA without AVX2 — so
nurlc keeps a tier as the set of extensions it needs: a function is
compiled for the union of the tiers whose primitives it uses, its
inline helpers' `.tier` copies are called only where their set is
contained, and a `simd @` function that reaches both AES and SHA is
cloned, gated and dispatched on both. `NURL_CPU_SHA=0` takes the tier
away. On AArch64 and under `--no-cpu-dispatch` `nurl_cpu_has_sha` is a
constant false and these primitives are stubs.

ARMv8's SHA-256 instructions divide the rounds differently, so AArch64
has primitives of its own, with ARM's semantics:
`sha256h(abcd, efgh, wk)` runs four rounds on the state halves
(A, B, C, D) and (E, F, G, H) — lanes 0…3 in that order — with the four
rounds' W + K in `wk`, and returns the new (A, B, C, D);
`sha256h2(efgh, abcd, wk)` returns the new (E, F, G, H) of the same four
rounds, given the (A, B, C, D) from before them. `sha256su0(w0, w1)` and
`sha256su1(x, w2, w3)` are the schedule's two halves:
`sha256su1(sha256su0(W[t..t+3], W[t+4..t+7]), W[t+8..t+11], W[t+12..t+15])`
is W[t+16..t+19]. A function using them is compiled with `+neon,+sha2`
and gated on `nurl_cpu_arm_sha2` (HWCAP_SHA2 / FEAT_SHA256), and
`NURL_CPU_SHA=0` takes them away too. `nurl_cpu_has_sha_arm` is a
constant false off AArch64, where these primitives are stubs. Each
question is a constant false off its own architecture, so the guarded
call folds away there.

**The IFMA tier** is AVX-512 IFMA on a ymm register (with AVX-512VL):
`nurl_v256_madd52lo(acc, a, b)` adds to each 64-bit lane of `acc` the
low 52 bits of the 104-bit product of the low 52 bits of `a`'s and
`b`'s lanes, `madd52hi` the 52 bits above them (VPMADD52LUQ /
VPMADD52HUQ). Like SHA it is on no chain with the AES tiers; it needs
x86-64-v4, so a `simd @` function that reaches it is emitted once, for
it, as for the VAES tiers. `NURL_CPU_IFMA=0` takes it away; on AArch64
and under `--no-cpu-dispatch` `nurl_cpu_has_ifma` is a constant false
and the primitives are stubs.

A `simd @` function reaches a tier through what it calls ONE call deep:
a function whose body uses the tier's primitives. An `inline` function
is not a call in that sense — it becomes part of the body — so one that
reaches a tier through other inline functions (a kernel written as
helpers of helpers) counts as the body's own: the whole chain is
compiled into the one tier body, its helpers' `.tier` copies inlined
ungated. An ordinary function between them still ends the reach, so a
software path that asks `nurl_cpu_has_*` before calling the hardware
one keeps its baseline clone.

**A wide vector crosses a call by pointer when the two sides' features
differ.** A `v256` travels in one ymm register where a function is
compiled with AVX and in two xmm registers where it is not (a `v512`:
one zmm, two ymm or four xmm), and LLVM does not reconcile a caller and
a callee that disagree — the callee reads half a vector. An ordinary
function with a vector signature is `alwaysinline`, so no call is left
to disagree; the functions that must stay out of line under features of
their own — a `simd` function's clones, a tier function called from
outside its tier — take their wide vectors through memory instead: the
body is emitted under `f.vabi` with each wide parameter as a pointer
(and a wide result written through a leading one), and `f` itself
keeps the language signature, has no features and is `alwaysinline`,
so it inlines into every caller and spills the vectors to the caller's
frame. A `simd` dispatcher with a wide signature does the same. A
struct holding a wide vector counts as one (an aggregate is passed
element by element), and so does an ordinary function taking one, which
is `alwaysinline` like any vector signature. An *indirect* call — a
closure, a trait-object method — cannot be given a pointer form both
sides know, so one carrying a wide vector is made from a featureless
`noinline` thunk per signature (`__nurl_vcall.N`) that takes the wide
arguments by pointer: every function whose address is taken is compiled
without features, and the thunk calls it under the same ones. The cost
is a store and a load per vector per call. (A `v128` needs none of this:
it is one xmm register under every x86-64 feature set.)

**Scalar bit primitives:** `nurl_ctz`, `nurl_clz`, `nurl_popcnt`,
`nurl_bswap32`, `nurl_bswap64`, `nurl_rotl32`, `nurl_rotr32`,
`nurl_rotl64`, `nurl_rotr64`. `ctz`/`clz` are defined at zero (they
return 64) rather than poison.

**Wide arithmetic** — integers wider than 64 bits, as limbs.
`nurl_umulhi(a, b)` gives the high half of a
product, and `nurl_smulhi(a, b)` the high half of the signed product
(one `imul`; with `*` it is a signed 128-bit result); these give the
high half of a sum and of a multiply-accumulate:

| Primitive | Value |
|---|---|
| `nurl_addc_lo/_hi(a, b, c)` | `a + b + c`, low 64 bits / carry-out |
| `nurl_subb_lo/_hi(a, b, c)` | `a − b − c`, low 64 bits / borrow-out |
| `nurl_mac_lo/_hi(a, b, c, d)` | `a·b + c + d`, low / high 64 bits |

`c` and `d` are the previous step's `_hi` (0 or 1 for addc/subb).
`nurl_mac` cannot overflow 128 bits for any 64-bit inputs: it is one limb
step of a schoolbook or Montgomery multiply. A chain of these primitives
lowers to the carry-flag sequence (`add; adc; …`, `sub; sbb; …` on
x86-64).

The `_lo` and `_hi` halves are `alwaysinline` over identical operands, so
the shared computation is CSEd and a pair costs one instruction — when
both are called on the same bindings. Load limbs into bindings first and
chain over those: on `. p k` operands read through a pointer, the two
halves reload memory and the computation is done twice.

**A row with two carry chains.** ADX (ADCX through CF, ADOX through OF)
with BMI2's MULX runs a multiply's low and high halves as two carry
chains at once. The unit is a whole row:

| Primitive | Value |
|---|---|
| `nurl_mac_row(rp, ap, n, b)` | `rp[0..n) += ap[0..n)·b`; returns the word above them |
| `nurl_p256_mulm(r, a, b)` / `nurl_p256_sqrm(r, a)` | P-256 Montgomery multiply / square of four-word operands; T when a kernel ran (ADX or mulq on x86-64), F elsewhere — the caller runs its portable form |
| `nurl_x25519_mulm(r, a, b)` / `nurl_x25519_sqrm(r, a)` | GF(2^255 − 19) multiply / square, lazily reduced; T on the ADX tier, F elsewhere |
| `nurl_cpu_has_adx()` | the ADX tier: BMI2 + ADX |

`rp` and `ap` are `*i` limb pointers, so only `unsafe` code may call
it. The result always fits n + 1 words, so the top word is returned
rather than added anywhere. On x86-64 the row asks `nurl_cpu_has_adx`
and runs inline asm (mulx / adcx / adox, loop control by `lea` and
`jrcxz`, which write no flag); elsewhere — a CPU without ADX, AArch64
(one carry flag, no ADOX equivalent), `--no-cpu-dispatch` — it is a
loop of `nurl_mac` steps. Every branch depends on `n` alone. There is no
gate: unlike the crypto tiers the row runs everywhere, and
`NURL_CPU_ADX=0` takes the asm away.

### 4.1c `v256` — the wide SIMD lane type

`v256` follows every rule of §4.1b one register wider: by-value, opaque
to the operators, every operation a `nurl_v256_*` primitive. Its carrier
is `<4 x i64>`, and each primitive bitcasts to the lanes it operates on.

256-bit vectors are baseline on no target. A `v256` kernel is correct on
any target (LLVM legalises `<4 x i64>` into two SSE2 or two NEON
registers) and uses 256-bit registers only where the function is
compiled with AVX2 — the `.x86v3` clone of a `simd` function (§3.3b).

| Group | Primitives |
|---|---|
| load / store | `nurl_v256_ld(*u) → v256`, `nurl_v256_st(*u, v256)` — unaligned |
| construct | `nurl_v256_zero`, `_set64(a b c d)`, `_bcast64(x)`, `_bcast16(x)`, `_bcast8(x)` |
| extract / insert | `nurl_v256_get64(v, i) → u64`, `_put64(v, i, x) → v256` |
| bitwise | `nurl_v256_xor`, `_and`, `_or`, `_andnot`, `_not` |
| 64-bit lanes | `nurl_v256_add64`, `_mul32u` (each lane's low 32 bits × the other's, a full 64-bit product: `vpmuludq`), `_shl64(v, n)`, `_shr64(v, n)`, `_rotl64(v, n)` |
| 32-bit lanes | `nurl_v256_add32`, `_sub32`, `_sra32(v, n)` (keeps the sign), `_rotl32(v, n)`, `_bcast32(x)` |
| byte compare | `nurl_v256_eqmask8(a, b) → u64`, `_ltmask8(a, b) → u64` (unsigned), `_sltmask8(a, b) → u64` (signed) — a bit for each of the 32 bytes |
| 16-bit lanes | `nurl_v256_add16`, `_sub16`, `_mullo16`, `_mulhi16`, `_sra16` |
| multiply and add | `nurl_v256_madd16(a, b)` — the products of the signed 16-bit lanes, each two neighbours added: eight 32-bit lanes |
| narrowing | `nurl_v256_packus16(a, b)`, `_packs32(a, b)` — v128's, within each 128-bit half: `a`'s lanes of it, then `b`'s |
| interleave | `nurl_v256_unpacklo8(a, b)`, `_unpackhi8`, `_unpacklo16`, `_unpackhi16`, `_unpacklo32`, `_unpackhi32`, `_unpacklo64`, `_unpackhi64` — within each 128-bit half, as `vpunpck*` |
| half permute | `nurl_v256_permlo128(a, b)` → low halves of a and b, `_permhi128` → high halves (`vperm2i128`) |
| lane shift | `nurl_v256_shrlane64(lo, hi)` → lo's lanes 1, 2, 3 and hi's lane 0: the pair hi:lo one 64-bit lane down (`valignq` with AVX-512VL) |

`_rotl32` by 8, 16 or 24 bits is emitted as a byte permutation (one
`vpshufb` on AVX2). `_mulhi16` is the high half of each signed 16-bit
lane product (one `vpmulhw` on AVX2).

Between the widths, for code that works on two 128-bit blocks a
register (the VAES tier, §4.1b): `nurl_v256_join128(lo, hi) → v256`,
`nurl_v256_lo128(v) → v128`, `_hi128(v) → v128`, and
`nurl_v256_bswap128(v)` — `nurl_v128_bswap128` within each half.

### 4.1d `v512` — four 128-bit lanes

`v512` is `<8 x i64>`: one AVX-512 zmm register, and two ymm or four xmm
registers elsewhere. It carries the AVX-512 VAES tier (§4.1b) and the
x86-64-v4 clone of a `simd v4` function (§3.3b). Like `v256` it is
correct on any target.

| Group | Primitives |
|---|---|
| load / store | `nurl_v512_ld(*u) → v512`, `nurl_v512_st(*u, v512)` — unaligned |
| construct | `nurl_v512_zero`, `_bcast128(v128)` (a `v128` in every lane), `_join256(lo, hi)` |
| extract | `nurl_v512_lo256(v) → v256`, `_hi256(v) → v256` |
| bitwise | `nurl_v512_xor`, `_and`, `_or` |
| lane arithmetic | `nurl_v512_add32`, `_add64` |
| 32-bit lanes | `nurl_v512_bcast32(i)` (a word in all sixteen lanes), `_rotl32(v, n)` (one VPROLD with AVX-512) |
| 64-bit lanes | `nurl_v512_bcast64(i)`, `_mul32u(a, b)` (each lane's low 32-bit halves multiplied to 64 bits: one VPMULUDQ), `_shl64(v, n)`, `_shr64(v, n)` (the count masked to the lane) |
| interleave | `nurl_v512_unpacklo32`, `_unpackhi32`, `_unpacklo64`, `_unpackhi64` — v256's, per 128-bit lane |
| 128-bit lanes | `nurl_v512_even128(a, b)` (a's lanes 0, 2, then b's lanes 0, 2), `_odd128(a, b)` (lanes 1, 3): two rounds of them transpose four registers' lanes |
| byte order | `nurl_v512_bswap128(v)` — the sixteen bytes of each lane reversed |
| crypto (AVX-512 VAES tier) | `nurl_v512_aesenc`, `_aesenclast`, `_aesdec`, `_aesdeclast`, `nurl_v512_clmul_ll/_hl/_lh/_hh` |

A function using a `v512` crypto primitive is compiled for x86-64-v4
with 512-bit vectors kept legal (`"min-legal-vector-width"="512"`;
x86-64-v4 otherwise prefers 256-bit ones and splits each operation in
two).

### 4.2 Pointer types

`*T` is a raw pointer to T. `*void` is rewritten to `i8*` in the IR
(LLVM forbids `void*`).

Reading or writing through a `*T`, casting to a pointer type (except
the null `# *T 0`), and calling a function that takes or hands back a
`*T` (`vec_data`, `slice_data`, `slice_from_raw`, a program's own
`→ *T`, …) are allowed only inside an `unsafe` function (§3.3d), whose
author vouches for those lifetimes. Safe code reaches a container's
buffer through a view instead — `string_data`, or a `Slice` of a `Vec`
or a string (`slice_from_vec`, `slice_of_str`) — and a view, like a
`vec_data` pointer in `unsafe` code, is tracked against its container
(docs/MEMORY.md §2.10).

### 4.3 Optional `?T`

`?T` lowers to `{ i1, T }`. The first field is the *Some* tag (1) or
*None* tag (0); the second field is the payload (well-defined only when
the tag is 1).

Construction: `@ ?T { T payload }` for Some, `@ ?T { F }` for None.

The tag is written `T` or `F`. A tag that is worked out (`@ ?i { c 5 }`)
is accepted where the payload owns nothing; where it owns something, the
literal is chosen instead: `? c { @ ?String { T s } } { @ ?String { F } }`.

Destructure with `??` match (§6.1) or `\` propagate (§6.4).

### 4.4 Slice `[T`

`[T` lowers to `{ T*, i64 }` — the data pointer and the length of a run of T
elements of a fixed length. A slice owns its buffer and its elements, as a
`( Vec T )` does: it moves, is lent, is copied (`( mem_dup xs )`) and is
dropped (§8) by the same rules, in a binding, a field, an option, another
slice or a closure. A view of elements something else owns is a
`( Slice T )` (`stdlib/core/slice.nu`).

It is written `[ T | ... ]` (§6.9). `@ [T { pointer length }` hands a buffer
from `nurl_alloc` or `malloc` over to a slice, which releases it: raw memory,
which only an `unsafe` function may touch.

### 4.5 Result `!T E`

`!T E` lowers to `{ i1, T, E }`: the tag (1 = Ok, 0 = Err) in field 0,
the Ok payload **by value** in field 1 (type T), and the Err payload
**by value** in field 2 (type E). The tag selects which slot is live;
the other is left zero. A struct payload is held in its slot by value. A
`void` payload (`!v E`) lowers its slot
to a one-byte `i1` placeholder that is never read. Direct field access
is `. r 0` (tag, via `??`), `. r 1` (Ok payload), `. r 2` (Err
payload). A payload read by its number is there, or the program panics, as
an index past a slice's end does: `. r 1` of an Err, `. r 2` of an Ok, `. o 1`
of a None. Only where zeros are a value of the payload's type (a number, an
option, a slice, a struct of those) is the read unchecked, and yields them.
`??` handles both sides. The tag of a literal is written `T` or `F`: it says
which of the two the value beside it is. The source-level NURL types of T and E are also preserved
separately for compile-time `\` try-propagation checking.

### 4.6 Function / closure types `(@ R P*)`

A function-typed *value* in NURL is a *closure* — a 16-byte struct
`{ R(i8*, P...)*, i8* }` holding a function pointer and an environment
pointer. The function pointer takes an implicit leading `i8*` env
argument.

A bare `@`-fn name is **not** a value. Using one in expression position
(e.g. `: c my_fn`) is a compile error; wrap it in a closure literal:

<!-- doctest-prelude
@ my_fn i x → i { ^ * x x }
-->
```nurl
: (@ i i) sq \ i x → i { ( my_fn x ) }
```

### 4.7 Structs and enums

A struct is `:` `Name` `{` field* `}`; a field is `type IDENT`,
its type and its name. A word right after a field's
type is its name, so `{ i P }` is one field `P` of type `i`. Fields are
accessed via `. obj field` (§6.6); a field without a name cannot be read.

A struct or an enum may be used anywhere in the program — by value as a
binding, a parameter, a return or a field, read field by field, made from
a variant and matched — above its declaration and above the import that
declares it: every struct's and enum's layout (field names and types,
variants and payloads, the drop it needs) is read before any function
body is compiled. Visibility (§3.3) applies wherever the type is named.

An enum is `:` `|` `Name` `{` variant* `}`; a variant is
`IDENT type*` — the variant name followed by zero or more payload types.
Each variant is an `i64` tag — its place in the declaration, 0 for the
first — written into the generated code as that number wherever the
variant is built or matched: the module holds no symbol for it, so a
variant may be named like anything the C library exports. The
enum value is `{ i64, i64, i64, ... }` sized to fit the variant with
the most payloads. Payload slots are uniformly `i64` — bit-complete for
every payload kind on every target (floats bitcast in and out, narrow
ints widen and truncate, pointers `ptrtoint`/`inttoptr`), including
wasm32, where pointers are 32 bits wide.

A struct that is one pointer lies in the slot itself: its only field is a
pointer, or a struct that is one in its turn, as a `String`, a `Vec`, a
`Box`, a `HashMap` and a library handle are. Every other struct, an enum
with payloads, an option, a result, a slice and a closure lies in a heap
block the enum owns, and so does a one-pointer struct with a destructor the
program wrote (`% Drop`, or a handle's own `S_drop` with a body that is not
empty), its own or that of a struct it wraps.

A variant whose payload is a struct or enum declared *later* in the file
parses correctly via a name pre-pass. Pattern matching binds one variable
per payload slot, with no fixed cap on the number of slots (§6.1).

### 4.8 Generics

Generic functions and structs are parameterised by a type-parameter
list `[T]`, `[K V]`, etc. Each distinct type-argument list used at a
call or type-instantiation site materialises one mangled monomorphic
copy:

```nurl
@ id [T] T x → T { ^ x }
( id [i] 42 )       // → @id__i64
( id [s] `hi` )     // → @id__i8ptr
```

A generic struct, like a generic function, may be declared anywhere among
the top-level declarations: below the functions, impls and structs that
name its instances, below another generic struct that has it as a field,
or in a file imported further down. Every template of the program is
collected before the first instance is made, so `( Wrap i )` has its
fields wherever it is written.

**A declared type's name holds no `__` past its leading underscores, and
does not end in `_`.** An instance of a generic type is spelled with its
type arguments after `__` — `( Arc Bag )` is `Arc__Bag`, `( Vec i )` is
`Vec__i64` — and every rule that asks what a type is (which generic it was
made from, which library handle it is, what its fields are) reads the
declared name, whole, up to that separator. The spelling is the
compiler's: a struct, enum or trait declared as `Arc__Bag` is refused
where it stands, with the rename (`Arc_Bag`, `ArcBag`), and so is one
declared as `Holder_`, whose last `_` would run into the separator
(`( Holder_ i )` would be spelled `Holder___i64`, a `Holder` of `_i64`).
`_private`
and `__internal` are names of a program's own — the leading underscores
are part of the name, though a generic struct's name may not start with
`__` — and a module's declarations imported under an
alias (`geo__Point`, §3.2) are judged by the part after the alias.

**A declared type's name is not `r` followed by digits only.** `r24` is how
the compiler names its own values in the code it writes (`%r24`), and a
type there is written with the same `%`, so a struct, enum or trait named
`r24` would be read as one of those values by the passes that rewrite
that code. It is refused where it stands, with the rename (`R24`,
`r24_t`); `r`, `rx` and `r2d2` are names of a program's own. A module's
type imported under an alias is judged by the part after the alias, as
above: its `r24` is refused however the module is imported, though behind
the alias it is spelled `geo__r24`.

**A type parameter named `T` or `F` replaces that boolean literal in its
body.** Monomorphisation substitutes the parameter through the body by
whole word, before the body is parsed, so in a template written `[T]` a
value-position `T` is rewritten along with the type positions — `? T { … }`
becomes `? i { … }`. `[T]` is fine in a body that never spells the boolean;
the standard library names its type variables `A`, `K`/`V`, `E`. When an
instantiation of a `[T]` / `[F]` template fails, the diagnostic names the
collision.

Type arguments at call sites and in type applications may be *compound
types*, not just base identifiers: a base IDENT (type keyword or named
type), a pointer, an option or a result (`*T`, `?T`, `??T`, `!T E`), a nested
generic or closure type (`( Pair K V )`, `( @ R P* )`), or a trait object (`%Trait`). For
example `( id [*Point] p )`, `( box [( Pair i s )] x )`,
`( vec_new [( @ i i )] )`, `( Vec %Show )` and `( Rc ?( @ v ) )` are all
accepted; each argument's lowered type is mangled into the call name. A
type with no one-word spelling of its own is mangled — and substituted
into the template — as its *slug*: a closure as `fn<N>` followed by
`_<len>_<slug>` for its return type and each parameter in turn
(`( @ i i )` → `fn1_3_i64_3_i64`, `( @ v )` → `fn0_4_void`), a result as
`rs_<len>_<T>_<E>`, a trait object as `dyn_<Trait>`. The lengths make the slug a prefix code, so it
reads back to exactly the type it was made from. Two shapes are not
accepted as a type argument: a bare anonymous slice (`[T`), and a result
whose value has no copy. Wrap either in a named struct.

A type parameter may carry one or more **trait bounds** via `: Trait`,
written `[A: Ord]`, `[K: Hash V]`, or `[A: Ord: Show]`. A bound is
checked at every instantiation: the concrete type substituted for the
variable MUST have an `impl` of the named trait, or the compiler rejects
the call naming the unsatisfied bound. Method dispatch inside the body
resolves to the concrete impl through monomorphisation; the bound is a
check, not a dispatch mechanism. The colon distinguishes a bound list from
a slice parameter type.

```nurl
@ my_max [A: Ord] A x A y → A { ? > ( ord_cmp x y ) 0 x y }   // A must impl Ord
```

The `Send` / `Sync` markers (§4.9) are the one exception to "MUST have an
`impl`": those two bounds are answered by the compiler's structural derivation,
so `[T: Send]` accepts `i`, `s` and `( Vec i )` with no impl block anywhere and
rejects `( Rc i )` with a message saying so.

Monomorphisation is deferred: instantiations are queued and emitted after
the main parse pass. A diagnostic raised in an instantiated body points
at the template's own line, with a note naming each instantiation and its
call site (§10.2).

### 4.9 Traits

A **trait** names a set of methods a type can implement; an **impl** supplies
them for one type. Both use the `%` sigil:

<!-- doctest-prelude
$ `stdlib/core/string.nu`
: Point { i x i y }
-->
```nurl
% Show [T] {                       // trait declaration; [T] is the Self type
    @ fmt T self → String          // required method (header only)
    @ println T self → v {         // default method (has a body)
        ( puts ( string_data ( fmt self ) ) )
    }
}
% Show Point {                     // impl of Show for Point
    @ fmt Point self → String { ^ ( string_from ( nurl_str_int . self x ) ) }
    // println is inherited from the default, specialised to Point
}
```

**Dispatch model — static, monomorphised, no runtime identity.** A bare-name
method call `( fmt p )` dispatches on the *first argument's type*: at emission
each `(method, type)` pair is a distinct function `method__<mangled-type>`
(`fmt__Point`), and the call is rewritten to it. There is **no vtable, no type
tag, no `Self` pointer** — a trait/impl has no runtime representation, and a
value carries no trait identity (dynamic dispatch through a `%Trait` object,
below, is the one exception).

**Default methods.** A method with a body in the trait is a default. An impl
that omits it gets a specialised copy with the trait's Self parameter `T`
substituted to the implementing type. An impl that provides the method
overrides the default.

**Coherence.** Each `(method, first-arg type)` pair may be registered by exactly
one impl. The compiler rejects, as a clear diagnostic rather than an LLVM
redefinition:

- a duplicate impl of the same trait for the same type;
- two type aliases that share an LLVM lowering (`i` and `i64`) implementing
  the same method — they collide on one dispatch key;
- two *different* traits each providing a same-named method for one type —
  bare-name dispatch cannot disambiguate, and the error names both traits.

**Bounds**: a generic type parameter constrains its argument to impl a
trait via `[A: Ord]` (§4.8).

**Supertraits.** A trait may require other traits with a `:` clause:

<!-- doctest-prelude
% Eq [T] { @ eq T a T b → b }
-->
```nurl
% Ord [T] : Eq { @ cmp T a T b → i }
```

`Ord : Eq` means *every type implementing `Ord` must also implement `Eq`* for
that same type. The obligation is enforced across the whole program (all
`$`-imports, any order) after signatures are collected; a missing supertrait
impl is a compile error naming it. `: Send` and `: Sync` are the exception:
they are derived, never implemented, so the derivation answers them where
each impl is (*Marker traits*, below). It composes transitively (`C : B`, `B : A`).
Because the supertrait impl is guaranteed to exist, a function bounded `[A:
Ord]` may freely call any supertrait method on `A` — dispatch resolves through
the supertrait impl the check proves present.

**Associated types.** A trait may declare per-impl type members; each impl binds
them, and the trait's methods may name them:

<!-- doctest-prelude
: IntBox { i v }
-->
```nurl
% Boxed [T] {
    type Elem                       // associated type
    @ unwrap T self → Elem
    @ first  T self Elem d → Elem { ^ ( unwrap self ) }   // default names Elem
}
% Boxed IntBox { type Elem i  @ unwrap IntBox self → i { ^ . self v } }   // Elem = i
```

In a default method the associated type is substituted to the impl's binding
(so `first`'s specialised copy for `IntBox` returns `i`). An impl must bind
exactly the trait's declared associated types — an unbound one, or a `type`
line naming an associated type the trait does not declare, is a compile error
at the impl. A binding is a single simple type name. An associated type is
usable only inside the trait's own method bodies and signatures; it cannot be
named as `A::Elem` at a generic call site
([docs/LIMITATIONS.md](LIMITATIONS.md), Traits).

**Ordering.** Trait declarations and their impls may appear in either order,
including across later or nested `$`-imports. The compiler collects the whole
program's explicit signatures and trait declarations before checking impl
associated-type bindings and registering omitted defaults. Supertrait checks
and dynamic vtables use that completed information. Import replay registers
each source impl once; distinct definitions remain distinct even on one line.

Explicit and default methods share signature registration: argument types,
arity, `inout` borrows and `sink` transfers are known before any caller is
emitted. Defaults therefore preserve the same calling and ownership
conventions as methods written in the impl.

**Marker traits — `Send` / `Sync`.** A trait with no methods carries no
behaviour; an impl of one is a pure *assertion about the type*. Five such
markers are declared in `stdlib/core/marker.nu` and given meaning by the
compiler:

```nurl
% Send [T] { }      // a value of T may MOVE to another thread
% Sync [T] { }      // two threads may reach ONE T at the same time
% NotSend [T] { }   // T must never cross a thread boundary
% NotSync [T] { }   // two threads must never reach one T at once
% Frozen [T] { }    // what a T lends is read-only (an RwLocked read guard)
```

Unlike every other trait, `Send` and `Sync` are **derived, not implemented**.
The compiler answers both questions by walking a type's whole graph — struct
fields, enum variant payloads, generic arguments, aggregate members, closure
captures — from four built-in cases: `Rc` is neither Send nor Sync (its
refcount is not atomic), and neither is its `Weak`, which upgrades to an `Rc`
on the same count; `Cell` is Send but not Sync (a raw byte buffer
with unsynchronised writes); a library handle whose copies are one state,
changed in place (a `PNCounter`, a `TcpConn`), is Send, and Sync only where
asserted; and a trait object
`%Trait` is Send only when its trait declares `: Send`, and Sync only with
`: Send Sync` (its box holds any type implementing the trait).
Everything else inherits from what it contains.

The derivation is enforced where a value crosses a thread boundary —
`thread_spawn`, `spawn` and `chan_send` — and it answers `[T: Send]`
and `[T: Sync]` bounds. An `Arc T` crosses only when its payload is Send
**and** Sync, because an Arc exists to be shared; an `ArcWeak T` is held to the
same, since it upgrades to that Arc. The bounds need no impl block for `i`,
`s`, or any struct of them.

Writing a marker impl **overrides** the derivation for that type and stops the
walk there. `% Send T { }` / `% Sync T { }` assert safety the compiler cannot
see (`Mutex` is a handle over raw pthread memory and is nonetheless what makes
contents shareable — `stdlib/std/thread.nu` marks it); `% NotSend T { }` / `% NotSync T { }` assert
danger it cannot see (an FFI handle is an `s`, and `s` is Send). A negative
marker outranks a positive one on the same type, and one on an instance
(`% NotSync ( W i ) { }`) outranks a positive one on its generic
(`unsafe % Sync W { }`). A positive impl is NURL's
spelling of Rust's `unsafe impl` — an assertion, not a proof — and outside
the standard library it is written so: `unsafe % Send T { }` (§3.3d). A
negative one only adds checks and needs no prefix. See
[`MEMORY.md` §6.5](MEMORY.md) for exactly what they do and do not guarantee.

**Dynamic dispatch — `%Trait` trait objects.** A trait may be used as a
**dynamic object** so that values of *different* concrete types can be handled
uniformly (e.g. a heterogeneous collection). Static dispatch is unchanged: a
`( fmt p )` on a concrete `Point` lowers to `fmt__Point`. The runtime
representation exists only for the `%Trait` object type.

<!-- doctest-prelude
: Dog { i woof }
: Robot { i beep }
-->
```nurl
% Speaker [T] { @ speak T self i vol → i }
% Speaker Dog   { @ speak Dog d   i vol → i { ^ * . d woof vol } }
% Speaker Robot { @ speak Robot r i vol → i { ^ + . r beep vol } }

@ announce %Speaker s i vol → i { ^ ( speak s vol ) }   // dispatches via vtable

: Dog d @ Dog { 2 }
: %Speaker sd ( dyn Speaker d )     // construct: box a Dog as a Speaker object
( announce sd 5 )                    // reaches Dog.speak with no static type known
```

- **Type `%Trait`** (type position) is a **fat pointer** lowered to
  `%dyn.<Trait> = type { i8*, i8* }`: a heap-boxed copy of the concrete value
  (field 0) paired with a per-impl **vtable** pointer (field 1). The vtable is a
  `[K x i8*]` constant whose slot 0 is the concrete destructor and slots 1..K are
  one thunk per method; each thunk adapts the uniform ABI `<ret>(i8* self, …)` to
  the concrete static method.
- **Construction `( dyn Trait value )`** boxes `value` (which must implement
  `Trait`) and pairs it with that impl's vtable.
- **Dispatch** is a bare-name call `( method obj )` whose first argument is a
  `%Trait`: the method's vtable slot is loaded and called indirectly. `Self`
  appears only as the erased `i8*` receiver; the other arguments are concrete.
- **Diamond upcasting.** A sub-trait object dispatches its supertraits' methods
  too: the vtable flattens the transitive supertrait method set (an override on
  the sub keeps the first slot), so a `%Pet` object can call the `Animal` methods
  `Pet : Animal` requires, including inherited **default** methods (which
  themselves call back through the object's dynamic dispatch).
- **Object safety.** A trait is usable as `%Trait` only if every method — and
  every supertrait's method — can be dispatched from an `i8*` self plus the
  signature: the trait has a `[T]` Self parameter, and no method (a) lacks a Self
  receiver, (b) names Self beyond the receiver, (c) consumes self by value
  (`sink`), or (d) mentions an associated type. Otherwise it is a compile error
  naming the offending method and reason (so an associated-type trait like
  `Boxed` is rejected as an object, not miscompiled).
- **Memory safety.** A `%Trait` binding is an owned value: it participates in the
  ordinary auto-drop / panic-unwind machinery via a synthesized `Drop` for
  `%dyn.<Trait>`, which runs the vtable's slot-0 destructor on the boxed value
  (freeing *its* owned resources transitively) and then frees the box.
- **Ownership through dyn.** A call through a `%Trait` object reaches whichever
  impl the object holds, and is checked as a call of all of them at once: what
  it may keep, consume or lend back of its arguments is the union of the
  impls' summaries, and the impl that ran answers per call whether its result
  is the caller's to drop (a fresh `String` or raw `s`) or lent (a field of
  `self`, a literal). Impls that disagree on keeping an argument, and an impl that keeps
  its receiver (the object only lends it), are rejected at the call
  (docs/MEMORY.md §1, "Methods"). `sink` and `inout` parameters other than the
  receiver dispatch as declared.
- **Threads.** A `%Trait` object's box holds whichever type implements the
  trait, and the object's type does not say which, so the object is neither
  `Send` nor `Sync` unless its trait promises it: `% Job [T] : Send { … }`
  lets a `%Job` move to another thread (a thread's or fiber's capture,
  `chan_send`, a `[T: Send]` bound), and `: Send Sync` lets one object be
  reached from several at once (an `Arc`'s payload, a `[T: Sync]` bound). The
  promise is kept where each impl is: a type implementing `Job` is held to
  `Send` by the derivation (*Marker traits*, above), and an impl for one that reaches
  an `Rc`, a `Cell` or a thread-bound handle is rejected there. It reaches
  through supertraits: `% Step [T] : Job` objects may move as well.

## 5. Statements

A *block* is `{ stmt* }`. Each statement is one of:

| Form | Statement kind |
|---|---|
| `:` ... | let binding (§5.1) |
| `=` ... | assignment (§5.2) |
| `;` `{` ... `}` | defer (§5.3) |
| `~` ... | loop / foreach / complement-as-statement (§5.4) |
| *expression* | expression statement (§5.5) |

### 5.1 Let `:`

```text
: ~? type? IDENT expr
```

Binds `IDENT` to the value of `expr`. The optional `~` prefix marks the
binding mutable (default immutable). The type annotation is optional
when inferable from the right-hand side; an identifier that names a
registered type is taken as the type annotation, otherwise the
plain-IDENT form is type-inferred. A name already bound as a *value* is
not a type, so the inferred form rebinds it.

<!-- doctest-prelude
$ `stdlib/core/string.nu`
@ add i a i b → i { ^ + a b }
-->
```nurl
: i n 0                          // explicit type
: ~ i x 0                        // mutable
: String s ( string_new )        // named type
: n ( add 1 2 )                  // inferred (rebinds n)
```

A binding whose RHS is a fresh heap allocation becomes the *owner* of
that allocation (§8).

### 5.2 Set `=`

```text
= IDENT expr
= '.' expr ( IDENT | INT | expr ) expr
```

Reassigns an existing binding (local or global), or writes a struct
field / array slot / slice element / pointer element via GEP + store.
An assignment produces no value. A block or conditional arm ending in an
assignment can be used as a statement. To use the stored value, read the
target after the assignment; the ordinary rules for that read apply.

Reassigning an *immutable* binding, a parameter (without `inout`
convention), or an immutable global is a compile error. A field or an
element of an immutable local binding can be written.

The index form is chosen by the LHS LLVM type:

| Object type | Index | Effect |
|---|---|---|
| struct pointer `%T*` | IDENT | field lookup (inside `unsafe` only) |
| raw pointer `T*` | INT literal | array slot, constant index (inside `unsafe` only) |
| raw pointer `T*` | expression | array slot, computed index (inside `unsafe` only) |
| slice `{ T*, i64 }` | INT or expr | slice element via data ptr |

The object may itself be a **field path**, so a struct inside a struct is
written in place — `= . . o inner x 7` — one GEP per navigation hop down to
the last container, which then takes the ordinary store (same width
coercion, same diagnostics). The chain is walked by **type**, not by
counting dots: a hop that is not an aggregate *is* the object and is loaded
as a value, which is how `= . . d op + . d olen k # u byte` — a `*u` field
indexed by an expression — keeps its meaning. Writing through a nested path
requires a base binding that owns its storage: a `:`-bound struct, or an
`inout` parameter (whose `__ptr` is the caller's address). A by-value
parameter has nothing to write through and is rejected (a single-hop store
to one is §7.2).

### 5.3 Defer `;`

```text
; { body }
```

Executes *body* when the enclosing function returns (LIFO order across
multiple defers).

- **Reachability-armed** — the body runs at function exit iff its `;`
  statement was actually executed. A defer inside an untaken branch
  does not run; a defer inside a loop body runs **once**, not once per
  iteration.
- **Nested registration** — a defer body can register further cleanup.
  After that body completes, its reached nested defers run in LIFO order
  before older cleanup. An unreached parent does not run its nested defers.
- **Ownership interaction** — a defer body may reference any owned
  value (string, slice, `% Drop` value, closure) whose binding was
  registered *before* the `;` statement; those values stay alive
  through the defer chain and are auto-dropped after it runs. Values
  bound *after* the last defer drop at their normal scope exit — at a
  way out (`^`, `\`, the body's end) that is first: they drop, then the
  chain runs, then the values bound before a defer drop, in reverse order
  of declaration. A defer that reads one of them through a holder that
  views it is a compile error. A defer armed on some paths only (in an
  arm, in a loop body) is checked at each way out as if it ran, as well
  as if it did not, and a binding a defer reads lives, with what it
  borrows, until the defer runs, even past the block it was bound in.
- **In a loop body** — a defer registered in an earlier round stays
  armed for the rest of the loop, and it reads each name's value as it
  was last bound. A binding of the loop body that a `;` further down its
  block may read is kept from its binding on, as are the values in sight
  at the head of the loop: a `break`, a `^` or a `\` above the `;`
  leaves them for the defer. Every round's value of such a binding lives
  until the function returns — a view of an earlier round's value that
  the defer still reads stays good — and is released after the defer
  chain, newest first. So a long loop whose defer keeps a
  value per round holds them all: register that defer outside the loop.
  A `^` or a `\` above the `;` runs the defer an earlier round armed,
  with what that round left: a binding the body makes between the way
  out and the `;` still holds the earlier round's value there. A defer
  that would read such a value after this round changed what it borrows
  from (a binding made before the loop given a new value or cleared), or
  that releases what that `^` hands back, is a compile error.
  Returning an owned value transfers it to the caller as usual. With
  several return paths, a pre-defer owned value is transferred on the
  paths that return it and dropped after the chain on the others. A
  defer that may run at such a return may read the value that `^`, or a
  returned or fall-off block, hands back, but releasing it, giving it or a
  field of it a new value, or handing it on is a compile error.
- `^` (return) and `\` (failure propagation) inside a defer body are
  compile errors — the chain runs during return; handle cleanup failures
  locally with `??`. A closure defined there has its own return context.
  `;` inside a closure body is a compile error (a
  closure is its own function; defer there would chain into the
  enclosing function).

### 5.4 Loop, foreach, complement-as-statement

The `~` token at statement position is *speculatively* parsed in this
order:

1. `~ IDENT IDENT …` or `~ IDENT . …` — foreach
2. `~ expr {` — while loop
3. otherwise — complement expression used for its side effects

```text
~ cond { body }              // while
~ x xs { ( puts x ) }        // foreach (xs is a slice or a Vec)
~ x . bag items { … }        // foreach over a field
```

In a foreach, the element binding is a *borrow* from the iterated
slice or `Vec`: it is not owned and is not dropped at iteration end. It is
bound for the body only: after the loop the name is the outer binding it
shadowed, if any. Iterating a value of any other type is a compile error,
and a call's result is bound to a name before the loop. Mutating
the iterated container from inside the loop body is rejected by the
borrow checker (§9.5).

### 5.4.1 `break` and `continue`

Loop control for the **innermost enclosing** `~` loop body:

<!-- doctest-prelude
@ skip i k → b { ^ == % k 2 1 }
@ done i k → b { ^ > k 7 }
: i n 10
-->
```nurl
: ~ i i 0
~ < i n {
    ? ( skip i ) { = i + i 1 continue } {}   // re-evaluate the loop condition
    ? ( done i ) { break    } {}   // leave the loop
    = i + i 1
}
```

Both **terminate the block they appear in**, exactly as `^` does —
anything after one in the same block is unreachable. Both are reserved
identifiers (§2.4.1).

Using either outside a `~` body is a compile error.

A closure literal's body is a function of its own: inside it, the
innermost enclosing loop is one written inside the body. A `break` or
`continue` there with no loop of its own is the same compile error; it
cannot leave a loop around the closure literal (return a value the
caller tests instead).

Both loop forms qualify — the while loop and the foreach. In a foreach,
`continue` advances to the next element, as reaching the end of the body
does.

A jump releases what the loop body owns at that point (§8.2), as the end
of the body does.

### 5.5 Expression statements

A statement may be any expression. The value is discarded.

A bare identifier that names a known callable (an `@`-function, an FFI
function, or a runtime builtin) is rejected at statement position with:

```text
error: bare identifier 'name' as a statement has no effect — calls in
       NURL are written '( name args )', not 'name args'. Did you
       forget the parens?
```

This catches the missing-parentheses call ``nurl_print `hello` ``.

## 6. Expressions

Every expression is in **prefix notation**: operator first, operands
after. Every operator has fixed, known *arity*, and there is no grouping
or closing delimiter: an expression's shape is fixed by the arities, so
the grammar has no precedence table. Parentheses appear only in function
calls `( f a b )`, function-type literals `(@ R P)`, generic-type
instantiation `( Name A )`, and the making of a trait object
`( dyn Trait value )`.

An operator short an operand consumes whatever follows; the compiler's
dead-value and arity diagnostics report the common shapes of that mistake
(§6.1).

### 6.1 Operator forms and arities

#### Strictly binary (2 operands)

```text
+ - * / %       arithmetic (integer + float)
< > <= >= == != comparison (yields b)
<< >>           integer shift
& |             logical (b) OR bitwise (integer); dispatched by LHS type
^^              XOR (integer or b; float is an error)
&& ||           strict logical (b only) — alternate spelling of & / |
```

On `b` operands `&`, `|`, `&&` and `||` short-circuit: the right operand is
evaluated only when the left one does not decide the result.

`<<` lowers to LLVM `shl`; `>>` uses `ashr` for signed operands and `lshr`
for unsigned operands. Counts must be nonnegative and smaller than the
operand's bit width. The compiler rejects an out-of-range constant count;
dynamic counts outside that range panic with `shift amount out of range`.
Counts are not implicitly masked to their low bits.

Integer `+`, `-` and `*` wrap at the operand width. Integer division and
remainder by zero panic with `division by zero` / `remainder by zero`.
Signed `MIN / -1` and `MIN % -1` panic with `division overflow` /
`remainder overflow`. These checks apply in every build. Floating division and remainder follow IEEE 754 (infinities,
NaN).

Comparison operators yield `b` (`i1`). All other binary operators
require operand types to match: mixing float/non-float,
pointer/non-pointer (outside equality-against-`0` null checks), two
registers of different integer or float widths, or a bool register with
an integer register is a compile error naming the cast to write. An
integer **literal** combined with a typed operand evaluates at the typed
operand's width and must fit it (`+ 300 u8val` is rejected, not
wrapped; an 8-bit operand, signed or not, takes -128..255); a bool
operand combined with an integer literal **widens** (`+ 10 flag` is 10 or 11 — `zext`, the binding law); an `f32` operand
combined with a float literal widens to `f` (`fpext`, lossless).

Arithmetic, shift and bitwise operators take numbers, never addresses:
two pointer or string operands are a compile error (join text with
`nurl_str_cat` for `s` or `string_concat` for `String`). Two bools
combine only with `&`, `|`, `&&`, `||`, `^^` and equality; arithmetic,
shifts and ordering on two bools are a compile error. Ordering two
typed pointers (`*T`, `*u`) compares their addresses. Ordering two texts
(`s`) is a compile error: where they lie in memory is no order of theirs,
`< ( nurl_str_cmp a b ) 0` is. `==` and `!=` compare a pointer with another pointer or
with the literal `0`; beside any other number the address is converted
first, `== # i p n`. A shift takes integers.

For an n-ary chain write n-1 operators:

<!-- doctest-prelude
: b a T
: b b T
: b c F
: b d T
-->
```nurl
: b all & a & b & c d        // a && b && c && d
: b any | | | a b c d        // a || b || c || d
```

The compiler rejects `? & a b c d { ... } { ... }` (where the bare `c` /
`d` would be consumed as the ternary's then/else and the `{ ... }` blocks
would become statements) as an error.

#### Unary (1 operand)

```text
! expr     logical NOT
^ expr     return
~ expr     bitwise complement (xor -1) for integers; fneg for f
\ expr     try-propagate (disambiguated from closure by lookahead, §6.4)
```

There are no unary arithmetic operators. To negate a value, use binary
minus against a literal zero or bitwise complement of zero:

<!-- doctest-prelude
: i x 5
-->
```nurl
: i neg - 0 x        // unary negate: 0 - x
: i ones ~ 0         // -1, useful for bit-twiddling
```

Negative *literals* are directly supported at the lexer level: a `-`
immediately followed by a digit (no whitespace) lexes as the start of a
negative INT or FLOAT token.

#### Ternary

```text
? cond then else
```

Both `then` and `else` are full expressions. A block expression `{ ... }`
is a common form. Branch types must match; mismatched branches degrade
to `void`, which the enclosing return/let then flags.

A `?` statement whose `then` block runs on to its end has a second block,
`{}` where there is nothing to do. The statement on the next line is
never its else branch: that is an error at the `}`. An else branch that
is itself a `?` starts on the line of the `}` before it:

<!-- doctest-prelude
: i n 2
-->
```nurl
? == n 0 {
    ( nurl_println `none` )
} ? == n 1 {
    ( nurl_println `one` )
} {
    ( nurl_println `many` )
}
```

A block that leaves (`^`, `break`, `continue`) needs no second one:
`? < n 0 { ^ 0 }` and the next statement on a line of its own. Nor does
a `?` that is the value of the block around it, where both sides give one.

#### Match

```text
?? expr { arm* }
```

Pattern match on an enum, `?T`, `!T E`, a `b` or an integer. Each arm is
`variant_or_pattern payload* → result`. Exhaustiveness is checked at
compile time: every variant MUST be covered, or a `_` wildcard arm
MUST be present. An arm for a variant that an earlier unconditional arm
(no literal constraint, no guard) already covers is rejected, so
constrained and guarded arms for a variant precede its unconditional
arm. Arms are tried in source order, and the first whose pattern and
guard match is taken.

A match on a `b` or an integer that gives a value needs an arm for every
value too: `T` and `F`, or a `_` arm (an integer always needs the `_`). Used
as a statement it may leave arms out, and does nothing for the rest.

Every arm that reaches the end of a value-producing match must produce
a value. A match with a fallthrough arm that produces no value can
still be used as a statement.

A pattern is one of:

- `IDENT` — a variant name (or the boolean pattern `T`/`F` when
  matching `?T`, `!T E` or a `b`).
- `_` — wildcard, covers all otherwise-unmatched variants.
- `IDENT | IDENT ...` — an **or-pattern**: one arm covering several
  tag-only variants (`Spring | Summer → ...`). Or-patterns take no
  payload binding, no literal constraint, and no guard.
- over an integer, `INT` or the name of an integer constant declared at
  the top of a file (`: i RED 1`), and several of them (`1 | 2 | RED → …`):
  the arm is taken where the value is one of these. A value outside the
  matched type is an error, and so is a name whose value is only known when
  the program runs.

A payload slot is one of:

- `IDENT` — binds the payload at that position.
- `INT` — compares equality with the payload value (literal constraint).

<!-- doctest-prelude
: | Val { JNull  JNum i  KeyPress i i  Ok i  Other }
@ key_event i c i m → s { ^ `key` }
: Val val @ Val { KeyPress 65 0 }
-->
```nurl
: s text ?? val {
    JNull        → `null`
    JNum n       → ( nurl_str_int n )
    KeyPress c m → ( key_event c m )    // 2-payload binding
    Ok 200       → `ok`                 // literal-constrained
    _            → `other`
}
```

A pattern arm binds one variable per payload slot (no fixed cap); it may
leave out trailing slots it does not read, but not name more than there are.

An arm may carry a **guard** — `? cond` after the payload, before the
`→` — evaluated *after* the payload bindings are in scope. A false guard
falls through to the next arm, so a guarded arm does **not** satisfy
exhaustiveness for its variant: a later catch-all (another arm for the
variant, or `_`) is still required. Guards are not allowed on a `_`
wildcard or an or-pattern.

<!-- doctest-prelude
: | Msg { Move i  Stop }
: Msg msg @ Msg { Move 3 }
-->
```nurl
: s dir ?? msg {
    Move n ? > n 0 → `forward`
    Move n         → `back-or-stay`    // catch-all for Move
    _              → `other`
}
```

### 6.2 Evaluation order

NURL evaluates expressions **left-to-right**. Function call arguments
are evaluated left-to-right and fully evaluated before the callee is
invoked. An argument passed to an `inout` parameter takes the address
of its binding when that argument is evaluated; the call happens after
every argument has been evaluated.

A binding whose type owns something (a `String`, a `Vec`, a type with a
destructor, a struct, an enum or an option that holds one), named as an
argument, is read when the call happens, whatever the parameter does with
it. It owns its value until then: a later argument that gives it a new
value gives the callee that value, `( f x { = x ( mk 9 ) 4 } )`, and one
that leaves the function or panics leaves `x` to its own scope. A value
that owns nothing (a number, a raw string, a struct of them) is read
where it stands.

An `inout` borrow therefore lives for the duration of the call. With `f`
taking its first parameter `inout`, the reads of `c` in `( f c ( g c ) )`
and `( f c . c n )` happen before the borrow starts and are accepted
(§9.4).

### 6.3 `^` return vs `^^` XOR

`^` is the **return** operator and is strictly unary: `^ expr` returns
`expr` from the enclosing function.

In a function declared `→ v` (returns nothing) a **bare `^`** — with no
following value expression — is a valid early return (it emits
`ret void`). The converse is rejected: giving `^` a value in a `→ v`
function (`^ 0`) is a compile error, as is a bare `^` in a
value-returning function (`^` with no expr where a return value is
required). `^ ( void_call )` is permitted — it tail-returns a `v` call.

`^^` (two adjacent carets, no whitespace) is the **XOR** operator and
is strictly binary: `^^ a b`. On integer operands it is bitwise XOR; on
`b` (i1) operands it is logical XOR (no short-circuit — `xor` cannot).
Float operands are a compile error.

`^ a b` returns `a`, and `b` never runs: a value behind the one that `^`
returns, on its line, is an error. The message gives the line with the
operator that is missing:

```text
error: '^' returns '+ a b', and 'c' behind it never runs. '+' takes two
       operands. Write '^ + + a b c' for '^ + a b c', or leave 'c' out.
```

The same holds of what is left over behind the value of a binding, an
assignment or a condition (`: i y + x 1 7`). (Behind an arm of a `?` or
`??` that starts with `^` stands the next arm.)

### 6.4 Closures and try-propagate (the `\` disambiguation)

The `\` token serves two purposes; the parser disambiguates by looking
at the next 1–3 tokens:

| Lookahead | Form |
|---|---|
| `→` | closure, zero params |
| `inout` | closure, `inout` first param |
| `TYPE_KW` / `*` / `?` / `[` / `!` / a type name | closure, leading param type |
| `(` then `@`, `TYPE_KW`, `*`, `?`, `??`, `[`, `!`, `\|` or a type name | closure, parenthesised param type |
| `IDENT IDENT →` | closure, single named param |
| anything else | try-propagate |

A type name is a declared struct or enum, a generic instance, `Vec`, or a
generic struct's own name (`\ ( Slice u ) s → …`). None of them can be
called, so none of them starts a `\ ( call )` try-expression.

```nurl
$ `stdlib/std/int.nu`

@ squared s src → !i ParseErr {
    : (@ i i) sq \ i x → i { * x x }    // closure
    : n \ ( int_parse src )             // try-propagate Result
    ^ @ !i ParseErr { T ( sq n ) }
}
```

`\ e` is the match `?? e { T v → v  F x → ^ @ !T E { F x } }`, or for an
option `?? e { T v → v  F → ^ @ ?T { F } }`: whose the payload is, and the
error, is what it is in that match (docs/MEMORY.md §2.2).

`\` propagation requires the **enclosing function** to return a
compatible `?` / `!` shape (same error type for results). At a site
that cannot propagate — a `→ i` `main`, a callback with a fixed
signature — use the leaf-site combinators from the stdlib instead of
nesting `??`: `res_expect` / `opt_expect` (payload or panic with your
message), `res_unwrap_or` / `res_unwrap_or_else` (payload or fallback),
and the `res_ok` / `res_err` / `opt_ok_or` bridges
(`stdlib/core/result.nu`, `stdlib/core/option.nu`).

A closure compiles to a 16-byte `{ fn_ptr, env_ptr }` value; its
captures are stored in a heap-allocated environment owned as §8.4
describes.

### 6.5 Function calls

```text
( fn [T+]? arg* )
```

The optional `[T+]` is a generic-instantiation type-argument list,
present only when `fn` is generic.

A call's first token must be an identifier. Operator tokens are not
callable: `( . obj field )` is rejected — write `. obj field` directly
without the parens.

#### Keyword arguments

A parameter may carry a **default value** — `= atom`, where
`atom` is a single token (a literal, a const name, or `T` / `F`):

```nurl
@ box s label i width = 10 s fill = `-` → v {
    // …
}
```

A call may then **omit** defaulted trailing arguments, and may pass any
argument **by name** with an `IDENT:` label. Named arguments may appear
in any order and follow any leading positional ones; omitted parameters
fall back to their defaults:

```nurl continue
( box `a` )                    // width=10  fill=`-`
( box `b` 3 )                  // width=3   fill=`-`
( box label: `d` fill: `=` )   // named, reordered; width defaults
( box `e` fill: `#` width: 5 ) // positional + named, reordered
```

Defaults are filled **at the call site** — the callee receives a full,
fixed-length argument list, so a defaulted function is an ordinary
fixed-arity function with no runtime cost. A positional argument after a
named one is rejected. A positional call fills from the end and stops at
the first omitted parameter with no default, so a default is usable
positionally only when every parameter after it also has one; a named
call can omit any defaulted parameter wherever it sits.

A default is an **argument**, and is type-checked as one, at the
declaration (`@ show f x = 1 → v` is rejected: `1` is an integer).

Defaults are **not** available on generic functions, FFI / variadic
declarations, or parameters carrying the `inout` / `sink` convention; all
four are rejected at the declaration. An `inout` argument is the address
of a mutable binding, which a default value does not have; a `sink`
parameter consumes its argument, which one value spliced into every call
cannot give more than once. In a call of a function with an `inout` or
`sink` parameter (declared or inferred) arguments are named in declaration
order, `( put x: n y: 3 )`, and so is a binding that owns heap storage in any
call. Arguments cannot be named in a call of a generic or foreign function, a
method or a closure.

#### Parameter conventions

A parameter may carry a leading convention marker — `in` (the default),
`inout` or `sink` — defined in §7.2.

#### Auto-inferred `sink`

A function whose body passes one of its own parameters — or a field or
the payload of one — to another function's `sink` slot has that parameter
**auto-inferred** as `sink` (a function that takes a field of its
parameter owns the rest of it, and drops it). A function that only hands
its parameter back (`^ p`) lends it: the caller keeps its binding, and the
result borrows from it. A raw string `s` is a `sink` only where it is
declared one ([docs/MEMORY.md §1](MEMORY.md)). Call
sites of such a wrapper see the same contract: the argument is moved, and
a later read is a use-after-move error. The inference runs to a fixed
point over ordinary bodies and generic instances, forward calls and every
argument position included. Names and return types never imply
consumption.

```nurl expect-error="'s' is used after it was moved"
$ `stdlib/core/string.nu`

@ take String s → v { ( string_free s ) }   // s auto-inferred sink

@ main → i {
    : String s ( string_from `hi` )
    ( take s )                              // s is consumed
    ( nurl_print ( string_data s ) )         // error: 's' is used after it was moved
    ^ 0
}
```

#### The package's version `( pkg_version )`

`( pkg_version )` is the `version` of the package the source file belongs
to — the one in the `[package]` table of the nearest `nurl.toml` above the
file — as a string literal (`s`). The compiler reads it when it reads the
file, so the program carries the version its manifest names and the number
is written in one place:

```nurl
$ `deps/cli/src/cli.nu`

: Cli c ( cli_new `tool` `what it does` ( pkg_version ) )
: s TOOL_VERSION ( pkg_version )             // a top-level constant too
```

Each file answers for its own package: a dependency's source reads the
dependency's manifest. A file with no `nurl.toml` above it, or one whose
`[package]` names no `version`, is a compile error. Only the exact form
`( pkg_version )` is read this way, so a function of that name that takes
arguments is an ordinary call.

### 6.6 Member access `.`

```text
. obj index
```

The compilation rule is chosen by the LLVM type of `obj`:

| Object type | Index | Effect |
|---|---|---|
| struct pointer `%T*` | IDENT | GEP field lookup + load (inside `unsafe` only) |
| raw pointer `T*` | INT | array slot, constant index (inside `unsafe` only) |
| raw pointer `T*` | expr | array slot, computed index (inside `unsafe` only) |
| `{ i1, T }` (opt `?T`) | 0 / 1 | tag / payload |
| `{ i1, T, E }` (res `!T E`) | 0 / 1 / 2 | tag / Ok payload / Err payload |
| slice `{ T*, i64 }` | INT, or IDENT (an index binding) | the element at that index, checked against the length: an index past it, or a binding below 0, panics as `slice_at` does; a negative literal does not compile |
| slice `{ T*, i64 }` | `ptr` / `length` | data ptr / length |
| named struct `%T` | IDENT | extractvalue by registered field idx |

An element store into a slice, `= . s k v`, takes an integer literal or
an expression for `k` and checks it the same way before it writes.

Everything else is a compile error that names what the object is and how
it is read: a struct's field by a number, a closure (it is called), an
enum value (it is matched; `# i e` is its tag), a trait object (its
methods are called).

### 6.7 Cast `#`

```text
# target_type expr
```

Explicit type coercion. Used for width changes, signed↔unsigned
reinterpretation, pointer casts, and the canonical closure-field-extract
pattern:

<!-- doctest-prelude
: Point { i x i y }
@ some_fn → i32 { ^ # i32 7 }
-->
```nurl
unsafe @ casts ( @ v ) closure → v {
    : i n # i ( some_fn )                   // i64-truncate / widen
    : *Point p # *Point ( nurl_alloc 16 )   // cast i8* to *Point
    : *u fp # *u closure 0                  // extract fn ptr from closure
    : *u env # *u closure 1                 // extract env ptr from closure
    ( nurl_free # s p )
}
```

Pointer casts (except the null `# *T 0`), closure fn / env extraction and
`nurl_alloc` compile only inside an `unsafe` function (§3.3d).

The trailing INT (0 or 1) is consumed only when the source expression
is a closure-shaped struct and the destination type is a pointer — the
common shape for feeding C-runtime callback APIs (`thread_spawn`,
signal handlers) the raw fn-ptr / env-ptr pair.

A struct converts to an integer or a pointer through its first field, and
a pointer converts back to a struct whose first field is a pointer (a
handle: `# ( Vec u ) p`). Where that first field is itself a struct
wrapping one pointer (`{ s ctl }`, as a library handle's
`( Shared T )` is), the cast follows it to that pointer: `# i h` and
`# Regex # s 0` work on such a handle as on a one-pointer one. Any other
aggregate first field has no scalar to take and is an error.

Float-to-integer casts truncate toward zero and use the target's signedness.
The truncated value must fit the target: `-128.9` converts to `i8(-128)` and
`-0.9` to `u8(0)`, but `128.0` does not fit `i8`. Out-of-range values, NaN and
infinities panic with `float-to-integer conversion out of range`. The same
rules apply when an integer cast extracts a floating first field from a
structure. A float-to-`b` cast is a compile error in both forms; write an
explicit comparison to produce a truth value.

### 6.8 Sizeof `Z`

```text
Z type
```

Byte size of *type* as an `i64`. The fold is keyed on the *LLVM* type:
a type lowering to `void` (`0`), `i64` (`8` — `i` and `u64`), `double`
(`8` — `f`), `i1` (`1` — `b`), or any pointer (`8` — `s`, `*T`) folds to
a compile-time constant. Every other type uses a `getelementptr null`
trick so LLVM computes the size at emission time, yielding the natural
width: `u` 1, `i8` 1, `i16` / `u16` 2, `i32` / `u32` 4, `f32` 4, and any
named or aggregate type. **`Z u` is therefore 1, not 8** — `u` is a
single byte.

### 6.9 Aggregate / slice literals

```text
@ type { expr* }            // aggregate / enum constructor
[ type | expr* ]            // slice literal
```

`@ Name { f0 f1 ... }` builds a struct, enum value, `?T` or `!T E` field
by field. An enum constructor names its variant, in front of the payload:
`@ Json { JNum 42 }`. `@ [T { }` is the empty slice; `@ [T { p n }`, an
address and a length, is raw memory and stands in `unsafe` code only
([MEMORY.md §6.2](MEMORY.md)), and so does `@ ( @ R P ) { … }`, a closure from
its code and its environment.

`[ T | v0 v1 v2 ]` allocates a heap array of 3 T values and returns a
slice owning the buffer: `{ T*, i64 }`, the data pointer (`. s ptr`) and
the length (`. s length`).

### 6.10 Channel select

A `??` whose scrutinee is *immediately* `{` has no value to match and is
parsed as a **Go-style channel select** (distinct from the `?? expr {`
match of §6.1). It proceeds with the **first ready** channel arm, in
source order (deterministic priority):

<!-- doctest-prelude
$ `stdlib/core/string.nu`
$ `stdlib/std/channel.nu`
@ work i n → v {}
@ handle String s → v {}
@ quit → v {}
: ( Channel i ) jobs ( chan_new [i] )
: ( Channel String ) control ( chan_new [String] )
-->
```nurl
?? {
    [i]      jobs    → o { ?? o { T n → ( work n )  F → ( quit ) } }
    [String] control → o { ?? o { T s → ( handle s ) F → ( quit ) } }
    _                → {}    // nothing ready
}
```

Each channel arm is `[ type ] chan_expr → IDENT { body }`: it receives
from `chan_expr` (a bare identifier or a parenthesised call, evaluated as
a borrow), binding the result to a `?T` option — `T v` yields a value,
`F` means the channel is closed and drained. With **no** `_` default arm
the select **blocks** until some channel is ready; with a `_` arm it
never blocks — the default runs when nothing is ready. Selects lower to
the rendezvous primitives in `stdlib/std/channel.nu`.

## 7. Functions

### 7.1 Declaration

```text
@ name [T]? param* → ret { body }
```

Function declarations are top-level only (the `@` token in expression
position is the aggregate-literal start). A function MUST have at
least the return-type arrow `→` and a body block.

A parameter may carry a **default value** `= atom`
(`@ sum3 i a i b = 100 i c = 1000 → i { ... }`); callers may then omit it
or pass it by name. See §6.5 for the call-site rules and restrictions.

### 7.2 Parameter conventions

NURL uses **mutable value semantics**. A parameter is one of three
conventions:

- **`in`** (default) — immutable borrow by value. Struct-typed
  parameters are copied into a fresh `alloca` at function entry;
  `= . p field val` inside the callee writes that local copy. A write
  nothing reads after it is lost, and a compile error; so is any for a
  struct of one field.
- **`inout`** — exclusive mutable borrow. Lowers to a `<T>*` parameter;
  the argument is passed by address, so the callee's writes land on
  the caller's storage. The argument MUST be a mutable (`: ~`) binding,
  a field target `. obj field` (also through a struct pointer, immutable
  binding or parameter included: the pointer stays, the memory it points
  to is written), or an element of a mutable typed-pointer binding
  `. pointer index` (an integer index, evaluated once; bounds are the
  caller's responsibility). The argument's type MUST equal the declared
  parameter type. Generic functions may take `inout` parameters too, and
  a function may be declared after its callers.
- **`sink`** — consume. The callee takes ownership; the caller's
  binding is marked moved and may not be used afterwards. The ABI is by
  value. The callee drops a `String`, `Vec`, owned slice, owning struct,
  handle enum, library handle or `Drop` value on exit unless it returns
  or transfers it onward. A raw `s` is handed over too: in safe code the
  callee releases it on exit unless it moves it on (returned, handed to
  another `sink`, adopted as a `String` with `string_adopt`), and the
  caller hands over its own string — which leaves the binding — or a
  copy of anything else ([`docs/MEMORY.md`](MEMORY.md) §1); in `unsafe`
  code and the standard library a raw `sink s` is managed by hand.

`in` / `inout` / `sink` are contextual keywords — recognised only as a
parameter's leading token. `inout` is additionally banned as a
parameter name.

A closure may take a parameter `inout` as well: its type spells it
`( @ R inout T )` and the literal `\ inout T x → R { … }`. The argument
is the caller's mutable binding (or a field of one), passed by address
exactly as to a function, so the closure changes the caller's value in
place. Three rules keep it exclusive: the argument must be a mutable
`: ~` binding; a closure value carries no summary of what it does, so
every view into an `inout` argument ends at the call (the closure may
move or free what it holds); and a closure may not be handed `inout` a
binding it also captures — nor may a call pass a binding (or a field of
one, `. c fds`) `inout` beside a closure argument, named or written inline,
that captures it — because inside, the parameter and the capture would be
two names for one value. `locked_update` and `locked_apply`
(stdlib/std/thread.nu) are built on it: they run a closure on a `Locked`
value where it lives, without moving it out and back. So are `vec_update`
and `vec_apply` (stdlib/core/vec.nu): they run one on a Vec's element in
place, the Vec passed `inout` so that a closure able to grow or shrink it
under that element is rejected. A closure captures a binding it only reads
by value; a `: ~` binding it assigns or hands to an `inout` parameter, by
pointer (§8.4), so a callback
can count, set a flag or hand a result out into its caller's binding —
and, holding a pointer into that frame, cannot outlive it (§9.3). A result can also come back as
the closure's return value (`vec_apply`, `locked_apply`) or through an
`inout` parameter.

A foreign (`&`) declaration may mark a parameter `inout` too: the C
function takes a pointer to a `T` it writes a result through, and the
argument is a mutable binding whose address is passed — nothing is
allocated for the result.

```nurl
& `libcuda` @ cuMemGetInfo_v2 inout i avail inout i total → i32

unsafe @ gpu_free_bytes → i {
    : ~ i avail 0
    : ~ i total 0
    : i32 rc ( cuMemGetInfo_v2 avail total )
    ^ avail
}
```

The parameter may be a struct too (`inout Timespec ts`): the C function
fills the caller's local in place.

A pointer or string parameter may say what the C function does with it:
`in` — it only reads, during the call, and its result
holds nothing of it (it keeps and frees nothing: a temporary handed there
is released after the call, and a frozen view may be passed); `sync` — it
changes what is there only atomically or under a lock of its own;
`nocapture` — its result holds nothing of it. Unmarked, a `*T` is taken to
be written through, and either kind may be kept or freed. So a string that
may reach an unmarked parameter is never released by its caller, since C
may still hold it. Mark `in` every parameter the C function only reads,
unless what it returns may point into that parameter (`memchr`, `strstr`,
`sqlite3_prepare_v2`'s `tail`): that one stays unmarked.

<!-- doctest-prelude
$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
: s dir `/tmp/app`
-->
```nurl
& `c` @ remove in s path → i32
: !v IoErr r ( file_delete ( nurl_str_cat dir `/data` ) )   // the path is released
```

A foreign function that returns a string it allocated, for the caller to
release, declares its result `sink s`: the binding the result lands in
owns it — it is released at scope exit, or handed on (`string_adopt`,
another `sink` parameter), like any owned string — so nothing frees it by
hand. Only a raw string `s` can be a `sink` result.

```nurl
$ `stdlib/core/string.nu`

& `c` @ strdup s src → sink s

unsafe @ copies → String {
    : s copy ( strdup `text` )      // released at scope exit
    : String owned ( string_adopt ( strdup `more` ) )
    ^ owned
}
```

### 7.3 Return ownership

Returning a fresh allocation **transfers ownership** to the caller. The
callee emits no drop for the returned value; the caller's binding
becomes the new owner (§8).

### 7.4 Tail-call optimisation

`^ ( fn args )` — a call that is the direct operand of `^` — emits an
LLVM `tail call` when all of:

- The callee's return type matches the caller's declared return type.
- The callee is not variadic.
- No pending owned-string / owned-slice / owned-struct-field / user-Drop
  / `;`-defer remains in scope.

LLVM converts a self-recursive tail call into a jump, allowing unbounded
recursion. Calls through trait / impl dispatch, closures and
function-pointer parameters are emitted as plain calls.

### 7.5 Generic functions

A generic function carries a `[T+]` type-parameter list immediately
after the function name:

```nurl
@ id [T] T x → T { ^ x }
```

Type arguments, mangling and bounds are as in §4.8. The body is stored as
source text at the declaration and re-parsed per instantiation.

Generic functions support the `inout` and `sink` parameter conventions;
explicit conventions are known before any caller is compiled, and
inferred consumption (§6.5) covers the compiled instances.

## 8. Memory model

NURL has no tracing GC (`Rc` cycles are collected, docs/MEMORY.md §7.7).
Heap allocations are managed by **single-owner auto-drop**: the compiler
tracks which binding owns each heap resource and inserts the matching
free at the end of that binding's scope. [docs/MEMORY.md](MEMORY.md) is
the canonical reference for ownership; this section states the model.

### 8.1 Single owner

A `:` binding becomes the **owner** of a heap resource when its
right-hand side is a *fresh allocation produced on the spot*:

- a slice literal `[ T | ... ]`,
- a slice-returning call,
- an allocating string call (`nurl_str_cat`, `_cat3` / `_cat4`,
  `_int`, `_float`, `_slice`, `nurl_read_file`),
- a named-struct literal `@ T { ... }` whose fields are themselves
  fresh allocations (each is tracked individually; a fresh raw string
  field only in `unsafe` code — in safe code a raw string in a value is
  a view, §9.12),
- a value of a type with a user `Drop` trait impl,
- a string literal or an owned string bound by a mutable string binding
  (`: ~ s`): the binding takes its own copy, and every value assigned to
  it after is fresh or its own copy,
- a `String`, a `Vec T`, or a struct whose fields own one (§8.5).

Binding an owner to another name moves its value or borrows it (§9.2), so
no resource ever has two owners.

### 8.2 Auto-drop

At the end of an owning binding's scope, the compiler emits the
matching `nurl_free` / typed-`*_free` / `drop__T`. A scope drops its
values newest first — the reverse of the order they were bound in, as in
Rust and C++ — so a value made from a view of another, bound after it,
is dropped before it. Reassigning an owned
binding (`= x <owned-call>`) frees the previous value once the new one is
made. Branch-local allocations (in a `?` / `??` / `~` arm) that the arm does not
yield are dropped when control flows out of that arm.

### 8.3 Drop trait

A `% Drop` impl `@ drop T self → v { ... }` is recognised by
convention: whenever an owned binding of type `T` reaches its
scope-exit point, the compiler inserts a call to `drop__<T-mangle>(self)`
before freeing any owned fields of `T`. The signature is fixed: one
parameter of the type itself, by value or `sink`, and no result; any
other is a compile error. So is a `% Drop` for a type that is no struct
or enum: a number, a pointer, a string, a slice, an option, a result or a
closure has no release of its own to define. A `drop` need not release the
fields the compiler manages (`String`, `Vec`, library handles); one it
releases by hand is skipped afterwards. A `drop` that panics does not keep
the other values from being released (docs/MEMORY.md §7.2). Because the method
runs at the drop, the drop is a use of the views the value holds (§9.14).

### 8.4 Closure environments

A closure's heap environment is **not** reference-counted. It is owned
wherever the closure is kept — a binding, a struct field, a slice, a
container's element, an option or a result, another closure's captures,
a spawned thread — and dropped by that owner; a temporary closure passed
to a call is dropped after the call, a returned closure's env belongs to
the caller, and a borrowed one stored into an owner is copied (copying a
closure copies its env, releasing everything it captured on drop).
A closure read out of a field, an option's payload or a container's
element borrows that owner: calling it after the owner died, was given a
new value or had the field replaced or its elements dropped is a compile
error. Freeing an env by hand is a compile
error. See [`docs/MEMORY.md` §7.5](MEMORY.md).

A closure *captures by pointer* a mutable (`: ~`) multi-field struct
binding, and any other mutable binding its body assigns or hands to an
`inout` parameter (see
[`docs/MEMORY.md` §2.3](MEMORY.md) for the lifetime rule): the env block
stores the caller's alloca pointer rather than a value snapshot, so writes
through the closure reach the caller's binding — `( vec_each v \ i x → v
{ = n + n 1 } )` counts into `n`, and `recover \ → v { = out ( f ) }`
hands `f`'s result out. A value assigned that way replaces the binding's,
which is dropped. One that only reads a binding takes a snapshot of it, as
immutable as the binding (an immutable one cannot reach an `inout`
parameter through it either). A
by-pointer capture borrows the caller's stack frame and MUST NOT
outlive it (§9.3).

### 8.5 `String`, `Vec` and owning structs

`String`, `Vec T`, every enum and plain struct whose fields own one, and
the library handles (a generic struct whose module defines `S_drop`:
`HashMap`, `Dict`, `Set`, `Deque`, `BTree`, `Box`, `Rc`, `Arc` —
docs/MEMORY.md §7.6) are dropped like any other owned value; no program needs
`string_free` / `vec_free` / `map_free`, which remain as an explicit early
release. Each owning
binding carries a drop flag, so a value is released exactly once
whichever way it leaves:

- storing it into a struct or enum literal, a field, or a container
  element moves it; a parameter stored into a container, or into an
  `inout` argument, is taken over from the caller, and one put into a
  literal is copied;
- `: ~ cur root` makes a cursor that borrows `root`'s value (an
  immutable `: cur root` moves it);
- a borrowed value stored into an owner is copied;
- a `?` / `??` join hands over what its chosen arm owned, and a fresh
  `? T` / `! T E` returned by a call owns its payload in the arm that
  binds it;
- `( mem_forget x )` (only inside an `unsafe` function, §3.3d) gives up
  `x`'s value for good — for a hand-written disposer;
- `( mem_take x )` (only inside an `unsafe` function) claims `x`'s value
  — for a container operation that hands an element out (`vec_pop`), so
  the element is owned, not lent.
- `( mem_put_back x )` (only inside an `unsafe` function) stores `x` back
  into the slot it was read from without copying it or taking it over —
  for an element setter.
- `( mem_drop_range [T] data from to )` (only inside an `unsafe`
  function) drops the elements `[from, to)` of the buffer at `data`, each
  a `T` its container has given up — for a container operation that
  shortens itself (`vec_truncate`, `vec_clear`, `vec_retain`). The elements go in index
  order, and one whose destructor panics does not keep the ones after it
  from being dropped (docs/MEMORY.md §7.2).
- `( mem_move_drop [T] a na b nb w v )` (only inside an `unsafe`
  function) moves the `na` elements at `a`, then the `nb` at `b` (a
  ring's second run; `0` for none), into a buffer of the release's own,
  writes `v` to the count word at `w` (`*i`), and drops them from the
  buffer in index order. A container whose elements' destructors may
  reach it releases them this way (`vec_clear`, `vec_truncate`,
  `vec_retain`, `deque_clear`): a destructor that pushes into the
  container writes into no slot the release still walks. The buffer is the
  runtime frame's own stack where the elements fit (512 bytes), the heap
  past that. A panic in one element's destructor goes on with the rest,
  as for `mem_drop_range`; for a `T` that owns nothing only the count is
  written.
- `( mem_field [P] f )` is the number of the field `f` in the struct `P`,
  counted from 0, for a `P` of 1 to 55 fields that are all numbers of eight
  bytes (`i`, `i64`, `u64`, `f`), with no `% Drop` and no `P_drop` of a
  library handle; anything else is a compile error that says which it is. A
  constant, and safe code: a list of records kept by columns takes
  its column by it (`( soa_f [Point] ps ( mem_field [Point] x ) )`,
  stdlib/std/soa.nu). Such a container is written once for every `P` with
  three more, all of them safe, since every pattern of bits is a value of
  such a field: `( mem_field_bits [P] r k )` is the field `k` of the record
  `r` as a `u64`, `( mem_with_field_bits [P] r k w )` is `r` with that field
  of the bits `w` (a `k` that is no field reads 0 and changes nothing), and
  `( mem_zero_fields [P] )` is the record of zeros. `( mem_field_kinds [P]
  Op )` is the number of fields, plus `256 << k` for each field `k` that is
  an `f`; `Op` names the container in the error for a `P` that will not do.
- `( mem_drop_runs_code [T] )` — one type or several, `[K V]` — is a
  constant `b`: may dropping a value of one of these types run code of
  the program's own (a `% Drop` anywhere inside it, a library handle, a
  closure, a trait object), which may panic? A container that releases
  its entries by hand asks it, and only then keeps a record of the
  release for a panic to go on with (`mem_release_rest`,
  stdlib/core/mem.nu; docs/MEMORY.md §7.2). It reads no memory and is not
  restricted to `unsafe` code.
- A type predicate is a constant of the generic instance being compiled
  (`mem_drop_runs_code`, `mem_cyclic`, `mem_rc_nested`, `mem_resource`).
  In the standard library and in an `unsafe` function — where these
  predicates are written — a STATEMENT `? ( predicate [T] ) { … } { … }`
  whose whole condition is one of them, with a block for the arm the
  constant leaves out, compiles only the arm it selects: the other arm is
  never run for this instance, so it is not generated, and what it names
  is not instantiated. A `?` whose value is taken, a condition that
  combines a predicate with anything else, and every `?` of safe code
  compile both arms as any `?` does.
- `( mem_replace [T] place x )` (stdlib/core/mem.nu, `unsafe`) puts `x`
  into the `inout` place and returns what the place held, owned — for
  taking a value out of a field (through a pointer too) and leaving
  another in its place.

See [`docs/MEMORY.md` §7.6](MEMORY.md) for the complete rules.

## 9. Borrow checker

The borrow checker is a static analysis of the program's core IR. It is
always on. Its findings are errors: the
compiler walks the whole program, reports every violation, and exits
non-zero. Each diagnostic names a fix. `--strict-borrowck` adds opt-in
checks ([docs/MEMORY.md §2.9](MEMORY.md)); `--walk-decides` decides
ownership with the borrow walk alone instead of the ownership engine.

The rules below are summaries. Each one's canonical statement, with its
exact scope and examples, is the [docs/MEMORY.md](MEMORY.md) section it
links; the soundness contract is docs/MEMORY.md §6.

### 9.1 Move (use-after-move)

A binding is *moved* when consumed: stored into an aggregate, an option
or a container, sent on a channel, returned, passed to an explicit or
inferred `sink` parameter, captured by a closure another thread or fiber
runs, or bound to another immutable name (§9.2). Reading it after a move
on any path is rejected. A value with nothing to release is copied
instead. ([docs/MEMORY.md §2.1](MEMORY.md))

### 9.2 Alias / double-free

`: T b a` and `= b a` move an owner and copy a borrow; `: ~ T b a`
borrows. A string binding (`s`) that owns its buffer is the exception:
`: s b a` makes `b` a view of `a`'s buffer, while `: ~ s b a` and `= b a`
give `b` its own copy. ([docs/MEMORY.md §2.2](MEMORY.md))

### 9.3 Escape analysis

A closure that captures a binding by pointer (§8.4) is a *stack
reference*. Returning it, storing it into a longer-lived container,
binding, `inout` parameter or field of one, handing it to a spawned
thread or fiber, or installing it as a signal handler is rejected — also
through an aggregate literal or field store that holds it, and through
the join of a `?` / `??`. ([docs/MEMORY.md §2.3](MEMORY.md))

### 9.4 Exclusive access at a call site

A binding passed `inout` to a call MUST NOT also be another
bare-identifier argument of the same call.

<!-- doctest-prelude
: Counter { i n i max }
@ swap_counters inout Counter a inout Counter b → v { : i t . a n = . a n . b n = . b n t }
: ~ Counter c @ Counter { 3 10 }
-->
```nurl expect-error="'c' is both mutably borrowed"
( swap_counters c c )   // error: 'c' is both mutably borrowed and
                         //         aliased by another argument
```

A plain-value read of the same binding in a nested argument
(`( f c ( g c ) )`, `( f c . c n )`, `f`'s first parameter `inout`)
completes before the
borrow starts (§6.2) and is accepted. A view or borrow does not end with
the read: an argument the callee may change (by its summary, or anything
raw code mutates) cannot also reach the call as a view or borrow through
another argument, nor as the same owner passed twice.
([docs/MEMORY.md §2.4](MEMORY.md))

### 9.5 Iterator invalidation

In a foreach `~ x xs { … }`, `xs` is borrowed for the body. Mutating it
in the body — through a container mutator on it or as an `inout`
argument — is rejected. A foreach over a field (`~ x . obj items`)
borrows that field only. An index loop (`~ < k n { … }`) borrows nothing.
A loop that frees or hands on its elements takes over the container it
iterates. ([docs/MEMORY.md §2.5](MEMORY.md))

### 9.6 Loop-carried move

A binding live before a `~` loop and consumed in the body, which the
body does not re-bind before the next read, is a use-after-move on the
second iteration and is rejected. ([docs/MEMORY.md §2.6](MEMORY.md))

### 9.7 Interprocedural escape

A stack reference passed to a function that lets that parameter escape
(stores it in a heap container, detaches it onto a thread), directly or
transitively, is rejected. Definition order does not matter.
([docs/MEMORY.md §2.7](MEMORY.md))

### 9.8 Return escape

The result of a call to a function that returns one of its parameters —
directly, inside a returned struct, inside a closure that captured it, or
through a local — carries that argument's stack references, and the
escape rules (§9.3, §9.7) apply to it. ([docs/MEMORY.md §2.8](MEMORY.md))

### 9.9 Closure captures

Calling a closure reads everything it captured: calling it after a
capture was released or moved is a use-after-move, and a closure whose
body changes a capture ends that capture's views and borrows when it runs
and is subject to §9.4 as a second route to the capture.
([docs/MEMORY.md §2.11](MEMORY.md))

### 9.10 Consume after store

A value stored into an owner — an aggregate literal, a container, a
callee that keeps it — belongs to that owner; releasing or reading it
again through the original name is rejected.
([docs/MEMORY.md §2.12](MEMORY.md))

### 9.11 Borrows and views

A read that does not take ownership is a *borrow* of its source; a
`string_data` pointer, a `Slice` of a `Vec` or a string, or a `vec_data`
pointer is a *view*. A borrow stored in an owner, sent, or handed to a
`sink` hands on a copy, and is refused where its type has none. A `: ~`
cursor over a binding is refused at a `sink`; stored in an owner, it takes
the binding's value along. A view stays a view wherever it is stored, and
may not be sent. Each ends when its source is moved, released or
reassigned (a view also at any mutation that may reallocate the buffer); a
use after that is rejected, wherever the borrow or view was stored.
([docs/MEMORY.md §2.10](MEMORY.md))

### 9.12 A raw string in a value is a view

A raw string (`s`) held by a struct, an option, an enum, a slice or a
container owns nothing (§3.3d). In safe code a fresh string cannot be
stored there or handed to a parameter that keeps it; hold a `String`, or
bind the string first and store the binding as a view.
([docs/MEMORY.md §2.13](MEMORY.md))

### 9.13 Frozen `Arc` payloads and thread sharing

An `Arc`'s payload, and whatever a `% Frozen` type lends (an `RwLocked`
read guard's value), is read-only in safe code. Mutable state shared
across threads lives in a `Locked`, an `RwLocked` taken for writing, or
an atomic; thread and fiber spawns check `Send` on their captures (§4.9).
A thread (or fiber) may take a second read guard of an `RwLocked` it
already reads; one that asks for a lock it already holds for writing, or
to write one it reads, panics instead of waiting for itself.
([docs/MEMORY.md §6.5](MEMORY.md))

### 9.14 Drop check

A value whose destructor may read a view it holds uses that view when it
is dropped; a source of the view that ends before that drop is rejected. So is a
view of a part of the same value that the value's release lets go first.
([docs/MEMORY.md §2.14](MEMORY.md))

### 9.15 What is NOT checked

The body of an `unsafe` (§3.3d) or `raw` (§3.3e) function: raw pointers,
pointer casts, the raw-memory primitives and foreign calls are its
author's (or, for `raw`, its `unsafe` caller's) to get right. What the
rules guarantee for every other program is stated in
[docs/MEMORY.md §6.2](MEMORY.md), and the trusted base in
docs/MEMORY.md §6.4.

## 10. Diagnostics

### 10.1 Errors as the API

Compiler errors are the primary user interface: a
grammar-legal shape that is almost certainly a mistake (a short operand,
`^ a b`, a bare callable as a statement, a use after a move through a
wrapper) is reported as an `error:` with a caret at the
position and the fix in the message. nurlc prints nothing about a program
it accepts; `--lint` adds findings tagged `warning:`. Diagnostic text is
UTF-8.

### 10.2 Diagnostic shape

Every diagnostic carries:

- A location prefix `file:line:col:`.
- A severity tag — `error:`, `note:` or, under `--lint`, `warning:`.
- A message naming the offending construct and pointing at a cure.
- The source line text.
- A caret line pointing at the column.

A check that runs once the whole program has been read — a missing
supertrait impl, a closure that would cross to another thread — has the
same shape: the position was recorded when the construct was scanned, and
the line is re-read from the source being compiled.

Example:

```text
foo.nu:6:3: error: bare identifier 'nurl_print' as a statement has no
                    effect — calls in NURL are written '( name args )',
                    not 'name args'. Did you forget the parens?
  nurl_print `oops`
  ^
```

**Re-parsed contexts.** A diagnostic raised inside a generic
instantiation's body is anchored at the **template's own** `file:line:col`
(the column is the file's, not the re-parsed body's), with the template
file's own line echoed; a `note:` line
follows for each instantiation the error is in, innermost first, naming
the instance with its type arguments as the program writes them and
anchored at the call that asked for it:

```text
stdlib/std/par.nu:44:87: error: chan_send would move this value …
                    : b _s ( chan_send [( ParOut B )] cl @ ( ParOut B ) { j ( f j ) } )
                                                                                      ^
main.nu:5:7: note: in 'par_map_index [B = ( Rc i )]', instantiated here — the error may depend on these type arguments
main.nu:8:26: note: in 'outer [A = ( Rc i )]', instantiated here — the error may depend on these type arguments
```

An instance no call asked for (a library handle's drop, copy or trace)
says what made it instead: `note: in 'Rc_drop [A = Node]', made for the
drop of '( Rc Node )', needed here`.
An error in a trait's default method is anchored at `<trait_default>`, the
re-parsed method, and ends in a suffix naming the method, the trait and
the impl type.

**Multi-error reporting.** One `nurlc` run reports the errors of *every*
failing top-level declaration, not just the first: a diagnostic aborts
only the declaration it fired in, the compiler resynchronises to the
next top-level declaration, and the run ends with an
`error: aborting due to N previous error(s)` summary and a non-zero
exit. Reporting is capped at 20 errors per run (`too many errors`).
Two scopes stay fail-fast (first error exits immediately): the
structural pre-scan passes that run before the main walk, and the
deferred stages after it (generic-instantiation flush). On wasm32-wasi
the resynchronisation mechanism is unavailable (no unwinding), so the
compiler degrades to fail-fast there. Any IR emitted after the first
error is garbage; the non-zero exit makes every caller discard it.

**Internal compiler errors.** If the compiler *itself* panics while
processing a declaration — as opposed to reporting a diagnostic about
the program — it prints an `internal compiler error:` report naming the
panic message, the file and approximate line being processed, and the
compiler version, asks for a bug report, and exits with status 3
(distinct from status 1, a rejected program).

## 11. Conformance

### 11.1 Grammar version

This document specifies **grammar v2.12**. The grammar is given formally
in [`spec/grammar.ebnf`](../spec/grammar.ebnf).

A conformant compiler accepts every program the grammar generates that
satisfies the rules of this document, rejects every other program, and
gives accepted programs the semantics defined here. A portable program
relies only on what this document and the grammar define.

### 11.2 Bootstrap

The reference compiler `compiler/nurlc.nu` is self-hosting. Its build is
a bootstrap from committed LLVM IR (`compiler/nurlc_lastgood.ll`) to a
fixed point: the compiler built by the compiler it built emits
byte-identical IR. Any compiler change that breaks the fixed point is a
regression. The procedure is in
[docs/BUILDING.md](BUILDING.md#bootstrap-chain).

## 12. References

- [`spec/grammar.ebnf`](../spec/grammar.ebnf) — authoritative grammar.
- [`docs/MEMORY.md`](MEMORY.md) — memory model and borrow checker
  programmer's guide.
- [`docs/FORMAT.md`](FORMAT.md) — `nurlfmt` rules.
- [`docs/ASYNC.md`](ASYNC.md) — async runtime design.
- [`README.md`](../README.md) — project overview.
- [`CHANGELOG.md`](../CHANGELOG.md) — release notes.

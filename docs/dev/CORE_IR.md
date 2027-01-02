# The core IR

The core IR is nurlc's per-function statement form of a program: its
variables and its statements in evaluation order, every producer bound
before its consumer. nurlc builds it during the fused walk. In a default
compile the ownership engine reads it and decides what to refuse and what
codegen's ownership answers are (§7); `--emit-core` prints it (§2); the
certificate tools read the printed form (§9). The design and its reasons
are [ADR 0004](../adr/0004-ownership-engine-over-core-ir.md). Read
[COMPILER_INTERNALS.md](COMPILER_INTERNALS.md) first: it describes the
walk this IR is built in.

```mermaid
flowchart LR
    src["source"] --> walk["fused walk (gen_expr, gen_stmt, ...)"]
    walk -- "hooks: core_*" --> builder["core IR builder (operand stack, g_core_*)"]
    walk --> llvm["LLVM IR text"]
    builder -- "core_fn_end" --> kept["kept functions (eng_keep_fn)"]
    builder -- "core_fn_end" --> text["printed IR (core_print_fn)"]
    kept -- "core_flush" --> engine["ownership engine (eng_main)"]
    engine --> diag["diagnostics"]
    engine -- "answers" --> llvm
    text -- "--emit-core" --> readers["tools/ncore, nurl-cert"]
```

## 1. What it is

Per function, closure bodies included: its variables and a list of
statements in evaluation order. It is the statement language of the formal
model (`formal/A2`), extended where NURL has more.

- A **variable** is a parameter, a binding, a capture of a closure body, or
  a temporary. Names are resolved: two bindings of one name are two
  variables.
- A **place** is a variable and a path: field names, `*` (an element),
  `#n` (the n-th member of an option, a result or another inline
  aggregate). A global is a place of its own, `g:name`.
- An **operand** is a place, or `c`: a value with nothing to track (a
  number, a literal, a unit variant, a global of numbers). The index
  argument of an element read (`vec_at`, `vec_get`, `slice_at`,
  `slice_get`, any instance) that is a literal number n is `c<n>`: still
  nothing to track, but the engine reads which element the result lies
  inside (`( vec_at vs 1 )` is `call vec_at__String 2 v1 c1`).
- **Every producer is bound before anything consumes it.** A call's
  result, a literal, a join, a value block, a closure and a try each land
  in a temporary. A consumer only ever sees an operand.
- **A call's argument is read where it is evaluated.** Codegen loads an
  argument passed by value where it reads it, before the arguments after
  it run. When a later argument runs statements of its own (a call, a
  store, a literal), each earlier argument that is a place is read there
  (`core_arg_read`): one that has nothing to release (a number, a raw
  string, a struct or an option of them) is bound to a temporary, `let t
  use <place>`, and the call is handed `t`, which views what the place
  does there; the place keeps its value. So is a closure, lent out of its
  binding. A number, a raw string, a closure or a `( Slice A )` that is a whole variable
  given its value once (a temporary, a binding with no `~`, a parameter
  that is not `inout`) needs no temporary: it is the same whenever it is
  read, and one that a later argument moved or ended is refused at the
  call (`__core_set_once`). An owner the call is given, lent or handed
  over, stays a place the call reads when it runs: codegen emits all the
  code of such an argument, the read, a copy and the hand-over, behind the
  other arguments (`__arg_when_called`). An `inout` argument stays a place
  too, and nothing of it is read or copied: codegen passes its address.
  A field of a literal or an element of a slice that may view something,
  and stands before one that runs statements, is bound to a temporary there
  too.

With `@ reset inout W w → i` and `@ g i a i b → i`, the statement
`^ ( g . w v ( reset w ) )` (`w` is `v1`) is:

```
let 2 use v1/v
eval call reset 1 v1
eval call g 2 v2 c
ret c
```

## 2. The text `--emit-core` prints

`nurlc --emit-core file.nu` checks the program as `--check` does, except
that the walk's ownership refusals are left to the IR's reader (§6), and
prints the IR on stdout instead of LLVM IR. `--engine` prints the same IR
followed by the engine's lines (§7). Each record is one line, its fields
separated by tabs; each statement is one line, its words separated by
spaces:

```
prim    <function> <modes> <result> <lends> <rholds> <effects> <stores> <consumes> <elems> <detaches> <invokes> <cloargs> <shares> <catches>
fn      <name> <return type> <parameter count> <line> <file> <flags> <template>
v       <id> <kind> <depth> <flags> <line> <value block> <name> <type>
<statements>
endfn
ty      <type> <class> <drops><flags> <base> A <n> <type>… F <n> (<field> <type>)… V <n> (<variant> <n> <type>…)…
virt    <virtual callee> <impl function>…
sum     <function> <parameter count> (<key>=<words>)…
init    <global> <function> <type>
unsafe  <file:line what>
version 7
```

The `prim` lines come first, then one `fn` … `endfn` block per function
in the order the functions were completed (a closure body before the
function it is written in), then the `ty`, `virt`, `sum`, `init` and
`unsafe` lines, and `version` last (`core_flush`).

This program:

```nurl
: Point { i x i y }

@ shift Point p i d → Point {
    ^ @ Point { + . p x d . p y }
}

@ main → i {
    : Point q ( shift @ Point { 1 2 } 3 )
    ^ ? > . q x 3 . q y 0
}
```

prints (`nurlc --emit-core p.nu`):

```
fn	shift	%Point	2	3	p.nu	0	
v	0	0	0	0	3	-1	p	%Point
v	1	0	0	0	3	-1	d	i64
v	2	2	1	0	4	-1		%Point
scope
line 4
eval scalar 2 v0/x v1
let 2 agg - 2 c v0/y	%Point
ret v2
line 5
drop 2
end
endfn
fn	main	i64	0	7	p.nu	0	
v	0	2	1	0	8	-1		%Point
v	1	2	1	0	8	-1		%Point
v	2	1	1	0	8	-1	q	%Point
v	3	2	1	0	9	-1		i64
scope
line 8
let 0 agg - 2 c c	%Point
let 1 call shift 2 v0 c
let 2 use v1
drop 1
drop 0
line 9
eval scalar 2 v2/x c
let 3 none
if c
scope
assign v3 use v2/y
end
else
scope
end
end
ret c
line 10
drop 3
end
endfn
ty	%Point	1	0---------	Point	A	0	F	2	x	i64	y	i64	V	0
ty	i64	1	0---------		A	0	F	0	V	0
sum	shift	2	safe=1	vkeeps=:	vholds=:	rviews=:	body_done=1
sum	main	0	safe=1	vkeeps=:	vholds=:	rviews=:	body_done=1
version	7
```

The sum `+ . p x d` is a computation of numbers: it is evaluated
(`eval scalar`) and its result is `c`, a value with nothing to track.
`--emit-core=values` names it (§8).

### The `fn` line

`<flags>` is a bit set:

| bit | meaning |
|---|---|
| 0 (1) | the body may use raw memory: `unsafe`, or a function of the standard library whose signature or body holds a raw construct (`__lib_body_raw`); a library function with none is safe code |
| 1 (2) | it crosses the raw boundary itself: a read or a store through a pointer, a cast that makes an address, a call only `unsafe` code may make (`bck_check_raw_call`'s rules, asked of every call) |
| 2 (4) | it calls a foreign function |
| 3 (8) | it may start a panic with no call the IR names: a check codegen writes inline (a division, a remainder or a shift checked at run time, a float-to-integer conversion, a payload read by its number, a closure capture's taken check; `core_note_panic_point`) |
| 4 (16) | it checks a slice index inline, a read or a store past the end (`core_note_slice_check`, which sets bit 3 as well) |

`<template>` is the generic an instance was made from, empty for a
function that is no instance.

### The `v` line

`<kind>`: 0 parameter, 1 binding, 2 temporary, 3 capture. `<depth>` counts
the scopes open where the variable was made. `<value block>` is the
temporary of the value block it was bound in, -1 for none. `<flags>`
(`CORE_VF_*` in the compiler for the ones above 8):

| flag | meaning |
|---|---|
| 1 | mutable (`: ~`) |
| 2 | an `inout` parameter |
| 4 | a `sink` parameter; on a capture, the closure takes the binding's value over as a `sink` takes its argument (`core_capture_owned`) |
| 8 | a capture taken by pointer: a `: ~` binding the closure assigns ([MEMORY.md §2.3](../MEMORY.md)) |
| 16 | a temporary made in an arm of a `?` join that the arm's value may view (`? c ( first ( text 1 ) ) …`). The walk hands it on past the join for the call that consumes the join to release, so in the IR it belongs to the enclosing statement: of the join's depth, not ended where the arm's scope ends, dropped where that statement drops its own |
| 32 | a closure binding given an owner's closure that the walk does not move: a second name of it (`core_second_name`) |
| 64 | a capture the body marks taken in its env when it gives it away; a later run panics (`core_capture_taken`); on a temporary, a literal codegen copied every field into that it was given lent: a returned one with a value of its own beside them, or one that moves nothing out of its names. It lends nothing |
| 128 | the literal a `\` try hands its failure on in (`let x agg F 1 e` in the try's `F` arm). Codegen hands a failure that cannot be copied on in it whole: a lend as the call lent it, the caller told per call whether it owns it (`mem_store_hown`), as `^` of the call's result would. A literal written `@ !T E { F e }` copies its field |
| 256 | a call's temporary (an option) whose payload codegen reads from a slot it can name (`vec_get`: `mem_note_vec_get`), and takes out of that slot where a consumer takes the payload whole (`mem_vget_consume`): the element leaves its container rather than going over as a copy |
| 512 | the value a `=` gave a by-pointer capture, which codegen copied in on the runs the call lent: the capture owns it; on a `:` raw string binding, codegen gave it a copy of its own |
| 1024 | a returned literal codegen made without copying a field it was given lent: the literal is a lend of what that field borrows, on the runs the function answers lent |
| 2048 | a capture of a closure returned where it is made (`^ \ …`, an arm of the join a `^` hands back, or an argument of the call it hands back), owned by the env: a handle, moved in from its binding, or a copy where the binding borrows or another argument names it; an option or a result owning one, always a copy (`core_capture_envown`). The engine reads it at a return whose value is the closure itself: only such a capture is taken over there (`__closure_owned_at`); on a temporary, with 64: a parameter the literal names whole was copied too, not taken over, because the value beside it only may be the literal's own |
| 4096 | a `:` binding of a call's result that codegen linked to no owner, because the callee is not compiled yet (defined below, a generic instance) |
| 8192 | a capture of a value its binding owns that cannot be copied, by a closure that stays in the frame: the env carries the binding's drop flag, so the body takes the value over only where it moves it out, the frame releases it otherwise, and releasing the closure releases nothing of it; on a temporary, a returned literal over a parameter named whole and other lends (it has 1024 as well): where the function takes that parameter over, codegen copied the others |
| 16384 | on a `:` raw string binding, codegen owns its string on every run (a fresh one, or a copy it was given), where without the flag a call may say per run whose it is; a call's temporary codegen gives an owner to the end of the scope, so no `drop` ends it: its type has a destructor of its own, or the field read out of it has no copy and may view another field. A field with no copy read out of it is a lend of it |
| 32768 | a capture of an `inout` parameter of the function that makes the closure, or of a capture of one, whose type has a copy: what the body hands on of it is a copy, so the value stays the caller's and the closure may run again |

### The `ty` line

`ty` lists every type the IR mentions, and the types those hold
(`core_print_types`). `<class>` is the borrow walk's binding class
(`bck_bind_class`). Then one digit and nine letters, each letter its own
or `-`:

| position | meaning |
|---|---|
| `1` / `0` | the type has something to release |
| `c` | the compiler's clone graph copies it: a String, a Vec, a struct or an option of those (`__clone_supported`) |
| `d` | its drop may read the views it holds: a `% Drop` of the program's own ([MEMORY.md §2.14](../MEMORY.md)) |
| `h` | its copy is a share of one object |
| `t` | two threads may use those shares at once ([MEMORY.md §6.5](../MEMORY.md)) |
| `z` | a field of it moves whole into a returned literal |
| `k` | a handle of the program's own with a copy, share, trace or crossing hook (`S_clone`, `S_share`, `S_trace` or `S_sendck` beside its `S_drop`, in a file that is not the standard library's): the compiler calls the hook where a value is copied, traced or sent, at no call the IR shows, so a reader that follows the program by its calls must know the type (`__core_own_hooked`). A `S_share` whose body only shares the handles its value holds (`@ Kit_share Kit k → Kit { ^ @ Kit { ( arc_clone [State] . k st ) } }`) does what a copy of the struct does, and is no such hook (`__core_hook_plain`) |
| `l` | the standard library defines it: a named type whose base is declared in a file of the standard library, or one whose file nurlc does not know. The raw pointers among its fields (an `Rc`'s `ctl`, a `Cell`'s `ptr` into its sibling block) are the library's to manage, where a raw string field of a struct of the program's own is a view of text ([MEMORY.md §2.13](../MEMORY.md); `__core_lib_ty`) |
| `s` | a share of a standard library handle's state that holds and runs nothing of the program's own: a library handle whose copy is a share of one object, with no hook of the program's own, whose fields and type arguments reach only the library's types, numbers and pointers (`Mutex`, `Response`, `Regex`, the `( Shared T )` inside each; `__core_lib_state`) |
| `o` | a copyable handle of the standard library whose state may hold values of the program's own, and that still runs none of the program's code where it is copied, released or sent (`( Arc State )`, `( HashMap String Entry )`): all it holds, at any depth, is numbers, `String`s, `Vec`s, structs and enums of those and other such handles; no closure, no `dyn` value, no pointer or raw text, no `% Drop` of the program's own and no hook that is `k`. Not one whose layout shows all it holds, a `Vec` of plain entries (`( Dict Json )`): a reader has its fields (`__core_lib_opaque`) |
| `p` | in the place of `o`: as `o`, but that values it holds have a `% Drop` of the program's own (`( Arc S )`, `S` with a destructor). Those destructors run where the last share ends, at no call the IR shows: a reader takes the handle for an `o`, and counts them among what a run enters (`__core_lib_opaque_drops`) |

Then its base name and its layout: `A` and its type arguments, `F` and its
fields (name, type), `V` and its variants (name, payload count, payload
types). A type argument, a field and a payload are LLVM types, but an
unsigned number keeps nurlc's own name, `u8`..`u64`, as a `v` line's type
does: a division, a comparison or a widening of a `u64` field is unsigned.

### The other records

- `virt` lists, for each `dyn` method the IR calls (`m__dyn__Trait`), the
  impl functions the call may run (`core_print_virts`).
- `prim` is the declared summary of a raw library function (§7,
  `eng_prims`), one line for each function the IR calls or defines, by
  name or template (`core_print_prims`). tools/ncore's checker reads
  these; it keeps no copy of its own.
- `sum` lists what the fused walk's own summaries and the ownership engine's
  hold for a function
  once every one is final: the tables of
  [COMPILER_INTERNALS.md](COMPILER_INTERNALS.md) ("escape analysis") by
  name, an empty answer left out (`sink=1`, `reallocs=0`, `rviews=:%0`,
  `lkind=20`, …; `core_print_sum` writes the list). One line for each
  function built, for the template of each instance, and for each
  function called that has no body here (a function of the runtime, an
  extern: `ret_owned`, `ffi`, `ffi_writes`). `ret_borrow=1` is a result
  that is a borrow on every call, and a word `%k` of `rviews` (a copy of
  the views argument k holds) is left out where that argument's type can
  hold no view (`__core_rviews`). `textw=1`: the function writes a text
  through a view of it, or hands one to what writes it, which the engine
  refuses (a literal's may not be written). `sharew=1`: the function
  changes in place what an `Arc` shares or a `% Frozen` handle lends, itself or
  through what it calls, which the engine refuses (other threads may read it).
  `ret_unowned=1` is raw text that no call hands over: each path of the
  body lends it, or answers what a function does of which the same holds,
  defined above it or below. One that is the function's own on some paths
  and out of a parameter on others (`retptr`) has `retdyn=1`, `retost=1` and
  a 2 in `lkind` for that parameter, as a `String` answered so has.
  `ret_text=1` is raw text that
  is the function's own on some paths and a literal on all the others.
  `retclomut=0` names the
  parameters whose storage a run of the closure the function hands back may
  change (`__core_retclo_mut`). The list answers for a function
  whose body crosses the raw boundary while its summary is not declared
  in source ([ADR 0004](../adr/0004-ownership-engine-over-core-ir.md),
  D2): the trust the compiler places in that function, written down.
  `tools/ncore/derive.py` reads it. The engine's words are joined to the
  walk's in `sink` (a parameter taken over: `serve` hands it to a thread in a
  closure), `drops`, `reallocs`, `ireallocs` and `replaces` (of an `inout`
  parameter, or one of a closure's body), where the walk has none of the
  parameter (`__core_eng_words`, AGORA-1830): they are the answers callers
  are checked by. `thru` names any other parameter whose function changes
  something the caller lends through it, `capmut` the variables of a
  closure body's captures that it changes, and `rlend` the parameters the
  result views, or holds a view of, that no other word of the line names.
  Of a result that the engine says is the caller's own on every call,
  viewing and holding nothing of a parameter, the line has no `ret_alias`,
  `retlend`, `retpart`, `ret_borrow`, `lsrc` or `lkind`; nor has one whose
  result is of numbers alone, which lends nothing. `pfields` names, for a body that may
  use raw memory, the fields it reads a parameter by (`pfields=0.in.name`),
  or the parameter whole (`0`): an effect the walk says of the parameter
  is one on what those fields hold.
- `init` lists, in the order they run, the module globals set at start by
  a function (`: ( Channel i ) g ( make )`): the binary's `main` calls
  `<function>` and stores its result in `<global>` before the program's
  `main` runs (`emit_global_inits`). No statement of the IR shows that
  call, so a reader that takes `main` as the entry must read these lines
  too (`core_print_inits`).
- `unsafe` lists what the program asks to be trusted, one line for each
  line `--unsafe-report` prints and in its order, the line as it prints
  it: an `unsafe` function, an `unsafe % Send` / `% Sync` assertion, a
  foreign function's `in` / `sync` / `nocapture` claim, each at its file
  and line (`core_print_unsafe`). The standard library's are not listed.
- `version` is the format's version. It says what a reader may rely on:
  from version 2 the `init` and `unsafe` records and seven letters of a `ty`
  line; from version 3 the `c<n>` operand and the letter `l`; from version 4
  that a call leaves nothing in an `inout` argument that the callee hands on
  whole, for an option, a slice and a result one of whose arms has an empty
  value as for a handle, and that the callee takes any other result over
  (docs/MEMORY.md §7.6); from version 5 the engine's words in a `sum` line; from
  version 6 its `textw`, without which no function writes a text; from version 7
  its `sharew`, without which none changes what threads share.
  Without the line, an IR that lacks such records
  cannot be told from one of a program that needs none, so a reader refuses
  an IR older than what it relies on: nurl-cert's certify one below version
  7 (`cert_core_version_ok`), tools/ncore one below version 4
  (`IR_VERSION`). A new flag of a `v` line leaves the version as it is: a
  program with a flag that tools/ncore does not know is one it does not
  check (`VF_KNOWN`); its types are compared all the same.

### Statements

| statement | meaning |
|---|---|
| `let <v> <rvalue>` | the variable is bound; `none` leaves it empty (a join's or a value block's temporary) |
| `assign <place> <rvalue>` | a store |
| `eval <rvalue>` | evaluated for its effects; the result is a number or nothing |
| `if <op>` … `else` … `end` | `?`, and the operand of `\|` / `&` that may not run. `if T` / `if F`: the condition is a literal |
| `match <op>`, `arm <pattern>` …, `end` | `??`; a payload binding is `let <v> payload <op> <variant> <i>` in its arm. The pattern is a variant, `T` / `F`, a number or `_`; an or-pattern's variants, each a word. `arm <variant> =`: the arm is taken only where its literal payloads hold (`A 7 →`), which the IR does not show. `arm <variant> ?`: a guard decides it too (`A n ? > n 3 →`), and the IR shows it: the arm's `scope` holds the guard's computation and then `if <op>` around the arm's body, the `if` its last statement; where the guard is false the arms after it decide (literal payloads of a guarded arm are not shown). The mark is on the arm line only (after an or-pattern's last variant): the arm's `payload` lines name the variant alone |
| `loop` … `loopcond <op>` … `end` | `~ cond { }`: the condition's statements, the condition, the body. `loopcond T`: the condition is a literal that is true (`~ T {`, `~ 1 {`), so the loop is left only by a `break` or a `^` |
| `foreach <v> <op>` … `end` | `~ x xs { }` |
| `scope` … `end` | a scope: what is bound in it is released at its `end` |
| `defer` … `end` | `; { }`: runs at every exit from here on |
| `drop <v>` | a temporary's statement ended |
| `ret <op>` (`-`: no value), `break`, `continue` | exits |
| `line <n>` | the statements that follow are on that source line |
| `nop` | nothing: a `~` the walk began as a loop that was a complement (`~ value`) |

Rvalues:

| rvalue | meaning |
|---|---|
| `use <op>` | a value handed to a new holder |
| `call <function> <n> <op>…` | every argument an operand, in parameter order |
| `callind <n> <op>…` | a call through a closure value, the first operand |
| `agg <variant> <n> <op>…` ⇥ `<type>` | a struct, enum, option, result or slice literal (`-`: no variant) |
| `closure <function> <n> <op>…` | a closure literal: its body's function and what it captures |
| `payload <op> <variant> <i>` | payload `i` of the matched value |
| `scalar <n> <op>…` | a computation of numbers that reads the operands |
| `opaque <token> <n> <op>…` | a construct the walk did not lower (§4) |

Operands: a place (`v3`, `v3/x`, `v3/*`, `v3/#0`, `g:name`), `c`, `c<n>`,
`T` / `F` (a literal condition), `?` (a value no hook named) and `-` (no
value).

A join (`?`, `??`), a value block and a try assign their arms' values to
one temporary declared before them. An arm is a scope: what it binds and
the temporaries it made are released at its `end`, after its value went to
the join's temporary.

## 3. How nurlc builds it

The compiler has no tree: `gen_expr` and its callees parse, type and emit
in one pass. The IR is built by the same pass, on an **operand stack**:

- **Every expression leaves exactly one operand.** `gen_expr` records the
  stack's height when it starts and calls `core_expr_exit` when its
  dispatch returns.
- A construct **pops what it consumed and pushes its own**: `gen_ident`
  pushes the name's place, a call pops its arguments and pushes its
  result's temporary, `. obj f` replaces the object by its field.
- **A statement leaves one operand** (`core_stmt_exit`). The block that
  holds it discards it before the next statement (`core_discard`), which
  is also where the temporaries the statement made are released. A tail's
  operand is the block's value, and its temporaries ride on to the
  statement around the block.

So an argument, a field or an arm never has to be threaded through the
compiler's functions: whatever evaluated it left it on the stack, in
evaluation order. There is one hook per construct, at the point where the
compiler itself has resolved what the construct is (which field, which
callee, which variant). The builder's functions are `core_*`; its state is
`g_core_*`, its tables `g_ct_*` (`CT_*` names each), its statement and
rvalue words `CO_*` and `RV_*`.

Functions with many ways out are lowered by a **wrapper**: the generator
keeps its name and becomes a few lines around its body
(`__gen_member_body`, `__gen_agg_lit_body`, `__gen_slice_literal_body`,
`__gen_field_store_body`, `__gen_call_kwargs_body`; a call's is
`__gen_call_nested`). The wrapper reads the operands the body left.

Variables are numbered per function. A binding's number is stored beside
its name in the scoped symbol table (`<name>__cv`), plus the builder's
nesting level times 2²⁰ (`CORE_VS`): a closure body tells its maker's
bindings (captures) from its own. A closure body, and a generic instance
compiled while another function is open, is built as its own function
(`core_fn_begin` / `core_fn_end`; `core_closure_begin` /
`core_closure_end` for a closure), and the enclosing function's builder is
set aside while it is.

When a function is complete (`core_fn_end`) its IR is printed into the
module's IR text (`core_print_fn`) unless the engine decides, and kept for
the engine (`eng_keep_fn`) when the engine runs. Where the engine decides
and does not read raw bodies (no `--engine-rawwalk`), a function that may
use raw memory stops being built once its body crosses the raw boundary
(`core_raw_use`): from there the builder records only whom it calls, and
the engine reads the function through its parameters and the walk's
answers.

A default compile builds the core IR, because the ownership engine reads
it. Under `--walk-decides` or `--walk-rows-off` alone none is built
(`g_core_on` 0), and every hook is one test of a global.

## 4. Completeness is checked, not assumed

A construct with no hook cannot leave the right operand by accident:

- `core_expr_exit` finds the stack one operand higher than at entry, or
  the construct is counted. A computation of numbers that left its
  operands on the stack is a `scalar` read of them. Anything else is an
  `opaque` rvalue and a `core-gap` line on stderr with the function and
  line (`__core_gap`).
- A closure literal, a try and a slice literal must be acknowledged by
  their own hook (`g_core_acks`): one operand left over is not their
  value.
- A name no hook bound is `core-gap name <name>`.
- The reader (`tools/ncore/fromnurlc.py`) checks every `call` of a
  compiled function against its parameter count.

`--emit-core` ends, on stderr, with `core: <n> construct(s) not lowered`
when any was not. `compiler/tests/core_ir.sh` (run by `./build.sh`) holds
the count at 0 over `compiler/tests/core_ir_shapes.nu` and the compiler's
own source, checks the statements each shape must become, and checks that
the LLVM IR of the shapes is the same bytes with the builder's hooks
idle. A new expression form gets its hook in the change that adds the
form.

## 5. Reading it

`tools/ncore` is the reference checker ([README](../../tools/ncore/README.md),
rules in [RULES.md](../../tools/ncore/RULES.md)). `fromnurlc.py` runs
nurlc and reads the IR into the form `check.py` checks:

```
cd tools/ncore
PYTHONUTF8=1 python run.py --list subset.txt
PYTHONUTF8=1 python run.py <probe>.nu
```

The walk runs as it does in a compile, so its summaries are final where
the `sum` lines are printed, and its refusals are let through (§6).

## 6. The walk's ownership refusals go through one door

A program the walk refuses on an ownership rule has to reach the IR whole:
the checker that reads the IR is asked the same question, and a function
the walk stopped in would be missing. Every ownership refusal the fused
walk makes goes through one family of functions:

| the refusal | goes through |
|---|---|
| the borrow walk's (`bck_*`) | `bck_emit_error` |
| a die-level one in `gen_*` (`a fresh string stored here is owned by nothing`, `would have to be copied here`, `is given back what this call may lend`, …) | `own_die`, `own_die_stmt`, `own_die_pos`, `own_die_file_pos` |
| the literal hand-offs decided at the module's end | `resolve_lit_handoffs` |

Each asks `g_walk_owns`. It is 1 in a compile and 0 under `--emit-core`,
`--emit-core=values`, `--engine`, `--engine-trace` and `--engine-only`:
the refusal is passed, the walk goes on, and the function is lowered. A
refusal that is no ownership rule (typing, the raw boundary, `Send` /
`Sync`, visibility) still stops the program: those stay the walk's. A new
ownership refusal in the walk uses the door, or the probes written for it
never reach the reference checker.

## 7. The ownership engine

The engine is the rule table of [tools/ncore/RULES.md](../../tools/ncore/RULES.md)
(the reference checker `tools/ncore/check.py`) written in the compiler,
over the same IR. In a default compile it decides: its findings are the
compile's errors, and its answers (what a call takes over, what is written
back, what a literal copies) are codegen's. The borrow walk then records
rows only for functions that may use raw memory (`g_walk_raw_only`), for
their summaries; a few of its checks still run on safe code before the
engine does and may refuse a program first (`bck_check_owned_fields_alias`:
a copy of a struct with owned raw-string or slice fields).

### Modes

| flags | core IR | the engine | the walk's ownership refusals |
|---|---|---|---|
| none (the default; as `--engine-answers --walk-raw-only`) | built, kept | decides and answers codegen | made (`g_walk_owns` 1); rows recorded for raw functions only |
| `--walk-decides` | not built | off | made; rows for every function |
| `--walk-rows-off` | not built | off | made; the borrow walk records no rows |
| `--engine-decides` | built, kept | decides beside the walk | made, and may refuse before the engine's verdict |
| `--engine-answers` | built, kept | decides and answers codegen | made; rows for every function |
| `--walk-raw-only` | built, kept | decides | made; rows for raw functions only |
| `--engine-only` | built, kept | decides | passed (`g_walk_owns` 0) |
| `--emit-core` | built, printed | off | passed; nothing is compiled |
| `--engine`, `--engine-trace` | built, printed | runs and prints | passed; nothing is compiled |

`--engine-rawwalk` (with a mode that runs the engine) makes the engine
read raw bodies itself instead of the walk's tables. `--engine-trace` names
each function on stderr as the engine reads it, and prints the summaries
it made; `--engine-trace2` says too what each variable is known to hold
before every statement.

### What `--engine` prints

After the IR:

```
ety   <type> <kind> <container of> <error side> <flags> <answers>     how it reads each type
eng   err <function> <line> <message>                                  a finding
eng   verdict runs-clean | rejected | skip <why>                       one line, last
```

For `p.nu` above:

```
ety	%Point	10	-	-	512	nc-----
ety	i64	0	-	-	0	nc-----
eng	verdict	runs-clean
```

For a use after a move:

```nurl expect-error="'xs' is used after it was moved"
$ `stdlib/core/vec.nu`

@ take sink ( Vec i ) xs → i { ^ ( vec_len [i] xs ) }

@ main → i {
    : ( Vec i ) xs ( vec_new [i] )
    : i a ( take xs )
    ^ + a ( vec_len [i] xs )
}
```

the IR of `main` is

```
fn	main	i64	0	5	m.nu	0	
v	0	2	1	0	6	-1		%Vec__i64
v	1	1	1	4096	6	-1	xs	%Vec__i64
v	2	1	1	0	7	-1	a	i64
scope
line 6
let 0 call vec_new__i64 0
let 1 use v0
drop 0
line 7
eval call take 1 v1
let 2 use c
line 8
eval call vec_len__i64 1 v1
eval scalar 2 v2 c
ret c
line 9
end
endfn
```

with `sum	take	1	sink=0	…` and `prim	vec_len	in	none	…` among
the records, and the engine ends with

```
eng	err	main	8	'xs' is used after it was moved: at line 7 it was handed to 'take', which takes it over. …
eng	verdict	rejected
```

A default compile reports the same finding as `m.nu:8:5: error: …`.

### Where it is

The engine is the "Ownership engine: …" sections of `compiler/nurlc.nu`
(`grep -n '^// ── Ownership engine' compiler/nurlc.nu`), between the core
IR builder's tables and `core_fn_begin`; its globals are in the
"Ownership engine" block near the top of the file.

| part | what |
|---|---|
| the kernel | word vectors named by a number (`wv_*`) and interned sequences (`sq_*`: a set is a sorted sequence, so it is one word, and a union is asked once). Every index is checked here |
| maps, the functions kept | `im_*`; `eng_keep_fn` keeps a function's IR until the module is done; `eng_link` links its blocks |
| types | `et_of` reads a type once from the walk's own tables; the questions the rules ask of it (`et_scalar`, `et_copyable`, `et_owning`, …) |
| paths, places, loans, values, states | a place is a variable and an interned path; a value (AV) is four words (ownership, the loans it is, the places it names, what it holds). A state is a few words of its own and a persistent tree of its variables' values (`st_*`): a node is shared by every state copied from it and copied only by the one that changes it, so a copy costs no word per variable, a join walks only the nodes two states do not share, and a walk over the values passes a node of empty ones at a step |
| loans in play | what an effect is asked about (`loans_in_play`): the loans a value of the state is or holds, those the statements being run made or took out of it, and those a `~` loop walks its container by. Each variable has a bit for every variable that was ever given a value with a loan on it (`g_ip_holders`), met with the bits of the values that hold anything in the state's tree. A loan that ended and that nothing has any more leaves the state's set of ended loans at the statement's end (`ip_settle`) |
| summaries | `tp2`…`tp5` (tuples kept for the module), `sm_*`; `eng_prims`, the declared summaries of raw library functions (the one table, printed as `prim` lines); `eng_derive`, the walk's own tables for the other raw functions ([ADR 0004](../adr/0004-ownership-engine-over-core-ir.md), D2) |
| the rules | `eng_read`, `eng_effect`, `eng_transfer`, `eng_apply_call`, `call_closure`, `eng_rvalue`, `eng_stmt` …: each the function of `check.py` it is named after |
| the driver | `eng_select` (which functions are walked: a function of the program is walked and reported on, a library function it reaches is trusted), `eng_check_module`, `eng_main` |

The kernel (word vectors, sequences, sets) is `unsafe`, and so are a few
helpers that read the builder's arrays or a string's bytes (`__im_slot`,
`eng_keep_fn`, `eng_str`, `eng_in`, `eng_byte`, `eng_digits`,
`eng_print_types`). The rules are safe code: they name vectors, sequences
and tuples by number and never hold a pointer.

### How it runs

```mermaid
flowchart TD
    pipe["module end (__compile_pipeline)"] --> flush["core_flush"]
    flush --> main["eng_main"]
    main --> sel["eng_select: functions to walk"]
    sel --> chk["eng_check_module"]
    chk --> fn["walk one function, callees first"]
    fn --> changed{"a summary it read changed?"}
    changed -- "yes" --> fn
    changed -- "no" --> out["findings: eng err / diagnostics"]
    chk --> ans["answers: eans# entries"]
    ans --> sub["eng_print_answered: #EA# markers in the held-back module-end text"]
```

At `core_flush`, on the whole module. Each walked function is checked
once, a callee before its callers; it is checked again only if a summary
it read has changed since (recursion, a closure's body reached through a
value). A loop is run until what holds at its head stops changing, and a
loop met again in the same state is not run again. What a function's last
check found is its findings. Where and why a loan ended or a variable
lost its value is recorded only by a run made again for a finding that
says so (`g_fc_explain`): a function without findings keeps no such
record. Only the end of a share (`LK_SHARE`) is recorded by every run:
whether a run of a closure gave the value away is a question of the rules
(`__given_by_a_run`). In a default compile the module-end text that carries ownership
answers (`emit_sink_flags`, `mem_emit_arg_flags`,
`mem_emit_view_flags`) is held back with markers; `eng_print_answered`
writes the engine's answer at each marker where it gives one, and the
walk's where it does not: the engine answers for every callee whose body
may not use raw memory, a library's as a program's, and the walk for the
raw ones.

### How it is compared

`tools/ncore/engcmp.py`:

```
PYTHONUTF8=1 python tools/ncore/engcmp.py --verdicts --jobs 8      every hole probe: the engine's verdict against the reference's
PYTHONUTF8=1 python tools/ncore/engcmp.py --list files.txt         its reading of every type against the reference's
```

`compiler/tests/core_ir.sh` holds three of its answers in the build: the
shapes run clean, a use after a move is found on its line, and the
compiler's own source runs clean. The open stages (drops and drop flags
from the engine, code generation from the core IR, summaries declared in
source) are in [ROADMAP.md](../../ROADMAP.md), "Compiler architecture".

## 8. Values (`--emit-core=values`)

The IR above is built for ownership: it says that a number was computed,
not which. `--emit-core=values` prints the same IR with the values a
functional model needs (`formal/F`): what each computation of numbers is,
each constant's value, each string literal's bytes. The engine runs beside
it for the `sum` lines, on the words before ` :: ` alone
(`__core_plain_words`), so both forms have the same ones; the engine's own
output is of the plain IR (`--engine…` is refused beside it). In every other mode
`g_core_vals` is 0 and the builder takes none of the paths below.

### 8.1 The grammar

Every value is bound to a temporary before it is read, and the line that
binds it goes on after ` :: ` with its values:

```
let <t> scalar 0 :: const <type> <decimal>          a number constant (a literal, or one codegen folded)
let <t> scalar <n> <operands> :: <op> <type>        a computation: its operator and its result's type
let <t> call <f> <n> <operands>                     a call's number, bound (plain IR leaves it `c`)
… call <f> <n> <operands> :: ffi <f>                 a call of a foreign function: its C symbol
… c … :: @<i>=x<hex bytes>                          a string literal, operand <i> of its line: its bytes
```

`main` of `p.nu` (§2) in the values IR:

```
let 0 scalar 0 :: const i64 1
let 1 scalar 0 :: const i64 2
let 2 agg - 2 v0 v1	%Point
let 3 scalar 0 :: const i64 3
let 4 call shift 2 v2 v3
let 5 use v4
…
line 9
let 6 scalar 0 :: const i64 3
let 7 scalar 2 v5/x v6 :: gt i1
let 8 none
if v7
scope
assign v8 use v5/y
end
else
scope
let 9 scalar 0 :: const i64 0
assign v8 use v9
drop 9
end
end
ret v8
```

A string literal stays `c` in the words, where the plain IR has it (the
ownership translation reads a literal argument as a literal, and a
temporary of `i8*` in its place would read as a raw text of its own); its
bytes go after ` :: ` as `@<i>=x<hex>`, `<i>` the operand's place among
the line's operands, counted from 0 in the order they are printed.

`<op>` is one of `add sub mul div rem shl shr and or xor eq ne lt le gt ge
not bnot conv` (`__core_val_op`, from the operator's token). The operands'
types are their places': a variable's (`v` lines), or a field's, through
its struct's `ty` line; signedness follows the type (`u8`…`u64` unsigned,
`i1` a `b`). A binary operator's operands are of the type it computes at:
codegen reads an integer constant at the other operand's width and widens
a `b` it adds to a number, and an `i8` beside a `u8` computes unsigned, so
an operand of another integer type is bound first through `conv` to that
type (`__core_val_coerce`). A field path (`v5/a`, `v14/p/a`) is of the
type at its end (`__core_place_ty`); an operand already of the
computation's type is left as it is. `== . x a . x b` on an `i8` and a
`u8` field is `let t scalar 1 v5/a :: conv u8`, then `eq` of `t` and
`v5/b`. A bitwise `&` / `|` computes at its result's type, the operands'
signedness joined. So the two operands of a binary computation on numbers
are of one type, and it is the stated one but for a comparison's `i1`:
`nurl-cert interp` and `fmodel` refuse an IR where they are not.
`<< 1 count` on an `i8` count is `let t1 … :: const i64 1`,
`let t2 scalar 1 t1 :: conv i8`, then `shl i8` of `t2`, so its limit is 8
on both paths.

A float computation, including a comparison of floats and a cast to a
float, keeps the plain form (§8.3). A cast of a float to an integer is
`conv` to the integer type: codegen checks it (out of range), and
`nurl-cert panics` lists it by that statement. A join of numbers
(`? c a b`, `?? … {}`) is the temporary its arms assign, not `c`; so is a
short-circuit `&` / `|` of flags (`core_sc_begin`: `b`'s value in the arm
`b` runs in, the deciding constant in the other). A cast of a number, `!`
and `~` are bound too (`conv`, `not`, `bnot`: `__core_val_unary`),
whatever their operand is: a whole variable, a field or element read, a
value. A cast's source type is the one `gen_cast` recorded
(`g_core_cast_sty`); a cast of an address or an aggregate is not bound,
and leaves its operand as in the plain IR. A constant argument is not
counted as a statement that runs (`__core_ran_from`), so binding it does
not move the earlier arguments' reads.

**The ownership readers read what they read.** The words after ` :: ` are
not among a statement's words: the shared reader
(`packages/nurl-cert/src/coreir.nu`) keeps them apart (`core_nvwords`,
`core_vword`). Beyond the ` :: ` the values IR differs from the plain IR
only in temporaries of numbers (bound where the plain IR said `c`), which
own nothing. `tools/ncore/values_parity.sh` (CI, certify workflow) checks
that over `tools/ncore/certify/` the translation's outcome and the
checker's verdict (`progOK2B` / `checkA2`) are the same from both IRs.

### 8.2 Why the values ride on the core IR

The builder's hooks already sit at every expression's exit
(`core_expr_exit`) and every call (`core_call`); there codegen has the
operator's token, the result's type and, for a constant, its LLVM operand,
which is the constant's decimal text. The ownership facts and the values
are then facts of the same statements, so a claim about values is about
the term the memory-safety certificate is about. A second lowering from
the source would repeat the elaboration the builder does once (bindings
of producers, argument order, joins), and two lowerings can disagree about
exactly that. A lift from the emitted LLVM IR has the values but not the
structure (scopes, which binding a register is, moves and drops) or the
ownership facts.

### 8.3 What stays unsaid

A computation the IR does not name keeps the plain form (`scalar n ops`
with no ` :: `): a float computation, a computation on a pointer, an
aggregate read in place for a call (`eval scalar 1 <place>`). An operand
that is still `c` (a unit variant, a float constant, a global of numbers)
carries no value. A reader of values treats each of these as *not
modelled*: the interpreter says so (`interp-unsupported: …`), and the
functional model marks the function `unsupported`. Nothing is guessed.
A join of raw text is not among them: each literal arm gives its value,
`assign vJ use c`, with the literal's bytes after the target in the
values IR (`core_arm_end`), and a reader takes the arm's bytes. Whether a
checked operator (`div`, `rem`, `shl`, `shr`) panics is the operator's own
row of the table below, so every check point is named by the line that
computes it.

### 8.4 What each operator means

The table is [docs/spec.md §6.1](../spec.md), written once in Lean as
`formal/F/Ops.lean` (`F.BinOp.run`, `F.UnOp.run`, over `BitVec`, each rule
checked by `decide`) and once in NURL as the interpreter
(`packages/nurl-cert/src/interp.nu`, `_ix_compute`):

| op | meaning |
|---|---|
| `add` `sub` `mul` | wrap at the width |
| `div` `rem` | by zero: panic (`division by zero`, `remainder by zero`); signed `MIN / -1`, `MIN % -1`: panic (`… overflow`); signed truncates toward zero, the remainder takes the dividend's sign; unsigned for `u*` |
| `shl` `shr` | a count below 0 or not below the width panics (`shift amount out of range`), never masked; `shr` is arithmetic for a signed type, logical for an unsigned one |
| `and` `or` `xor` | bitwise (a `b` is one bit) |
| `eq` `ne` `lt` `le` `gt` `ge` | a `b`; signed or unsigned by the operands' type |
| `not` | `!`, of a `b` only (`xor 1`) |
| `bnot` | `~`: `xor -1` |
| `conv` | a cast: a widening extends by the source's sign, a narrowing truncates |

Floats are not in the table: their claims are `not-claimed`.

### 8.5 The interpreter and its harness

`nurl-cert interp <prog.core>` runs a values IR from `main`: its stdout,
and main's value as the process status; `nurl panic: …` and 134 for a
panic; `interp-unsupported: <why>` and 3 for what it does not run. It is a
test device, untrusted. `tools/ncore/interp.sh` (CI, certify workflow)
runs it over the programs of `compiler/tests/` the suite runs (their
goldens are the binary's output) and `examples/` (built and run), and
compares: every program it runs must agree with the binary, stdout and
status; the rest are counted by reason. A mismatch is an IR gap or a
compiler bug.

It runs integer programs with calls (`inout` parameters written back),
joins, loops, `break` / `continue`, constants of strings and the runtime's
printers; structs, options, results and enums (`agg`, `payload`, places
with `/<field>`, `match` / `arm`), `foreach` over a Vec, and closures that
capture by value (`closure`, `callind`). The library runs at its API, not
its raw code: `vec_new`, `vec_push`, `vec_at`, `vec_len`, `vec_pop`,
`vec_free` and their kin, `string_from`, `string_push_str`, `string_len`,
`string_data` and theirs, act on the interpreter's own Vec or String as
their rows in `formal/B/Summaries.lean` say, never through `nurl_zalloc`
(`_ix_api`); the runtime's raw-text functions (`strlen`, `strcmp`,
`nurl_str_int`) do what C says. A copy of an aggregate is its own; a Vec
or a String is moved or lent, never copied by a `use`. A variable read
before any statement gave it a value is not run (never read as 0): the
frame keeps, for each variable, whether it has one.

### 8.6 Cost

The values form is built only under `--emit-core=values`; in every other
mode none of its paths run, and an ordinary compile's LLVM IR and
`--emit-core` output do not depend on it.

## 9. The certificate translator

`nurl-cert certify` (`packages/nurl-cert`) compiles the program with
`nurlc --emit-core` and keeps the output as the bundle's `Program.core`.
It reads it into records with `packages/nurl-cert/src/coreir.nu` (the
text of §2) and:

- refuses an IR older than version 7 (`cert_core_version_ok`);
- translates each function into a term of `formal/A2`'s calculus
  (`packages/nurl-cert/src/tolean.nu`), written as `Program.lean` for the
  verified checker of `formal/C` to decide. Each `init` line is a
  module global's declaration in the term (`globals`, A3.6): the function
  that makes it and its type. A program with a type whose `ty` line has `k`
  runs code no statement shows, and is refused whole;
- writes the IR as words (`packages/nurl-cert/src/words.nu`) into
  `Elab.lean`, where the Lean kernel builds the term from the words itself
  (`C.Elab.elabIR`) and proves it is `Program.lean`'s (`Cert.elab`); a
  bundle with `Elab.lean` does not rest on the translator for the term.
  `C.Elab` passes over `prim` and `unsafe` lines and reads the `init` lines
  into those declarations (`declsOf`, `elabIRG`);
- makes the ledger's `unsafe-<n>` rows from the `unsafe` lines, which
  `nurl-cert verify` makes again from `Program.core`;
- for the functional model (`F.model`), compiles again with
  `--emit-core=values` (`Model.core`, §8) and translates it in its values
  mode (`packages/nurl-cert/src/fmodel.nu`).

The core IR has no semantics of its own: each encoding of a NURL construct
into A2 is a ledger row. [CERTIFICATE.md](CERTIFICATE.md) describes the
bundle and its claims; [TRANSLATION_TRUST.md](TRANSLATION_TRUST.md) the
encodings and what each rests on.

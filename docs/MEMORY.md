# NURL Memory Model

This document describes how NURL manages memory: who owns a heap
allocation, when it is released, which rules the compiler enforces, and
what the resulting guarantee covers. The raw-memory boundary itself is
specified in spec §3.3d.

## TL;DR

- **Single owner, deterministic drop.** Every value that holds memory has
  exactly one owner, and the compiler releases it when the owner's scope
  ends. There is no garbage collector. `String`, `Vec`, the structs and
  enums that hold them, closures and the library containers (`HashMap`,
  `Set`, `Deque`, `BTree`, `Box`, `Rc`, `Arc`) are dropped by the compiler
  (§7.6). Opaque library state (`Mutex`, `Channel`, `Regex`, `File`,
  `TlsConn`, …) is a handle over a counted block that its last copy
  releases.
- **Nothing is released by hand.** `vec_free`, `string_free`, `*_close`
  and the other release calls remain as an optional *early* release. Raw
  memory (`nurl_alloc`, `nurl_free`, `mem_forget`, `*T` access, foreign
  calls) exists only inside `unsafe` functions.
- **Owned values move; reads borrow.** Storing, sending, returning or
  handing a value to a `sink` parameter moves it, and the old name is
  gone. A read that does not take ownership (`vec_get`, a field read,
  `string_data`) is a borrow that ends when its source is moved,
  released, reassigned or reallocated (§6.2).
- **The guarantee (§6.2).** Every program the compiler accepts outside
  the bodies of `unsafe` functions is memory-safe and leak-free, data
  races and the panic path included. Each hole found so far is a probe in
  `tools/fuzz/holes/` that CI holds rejected or clean under the
  sanitizers; the ones known open are listed in LIMITATIONS.md while
  their fix is in progress. A view is tracked wherever it goes (§2.10).
- **Conservative, with a fix.** A program the rules cannot prove safe is
  rejected. Each diagnostic names the rule and a concrete change that
  satisfies it (§6.3).
- **Cycles.** `Rc` cycles are collected, and only types that can form one
  pay for it. Cycles of thread-shared handles are rejected at compile
  time (§7.7).

## 1. Ownership and auto-drop

NURL has no garbage collector. Values live on the stack by default, heap
memory comes from the runtime allocator, and the compiler tracks which
binding owns each heap value and emits its release.

### What gets owned

A binding owns a value when its initialiser produces a fresh one:

- a slice literal `[ T | … ]` or a slice-returning call,
- an allocating string call (`nurl_str_cat`, `nurl_str_int`,
  `nurl_read_file`, `nurl_argv_get`, …),
- a constructor of a `String`, `Vec`, owning struct, enum, closure or
  library handle,
- a named-struct literal `@ T { … }` whose fields are fresh values (each
  field is tracked on its own; a fresh raw string field only in `unsafe`
  code — in safe code a raw string in a value is a view, §2.13),
- a value of a type with a `% Drop` impl,
- a mutable string binding born from a literal or an owned string: it
  takes its own copy, and a copy of every value assigned to it after.

At the end of the owner's scope the compiler emits the matching drop.
Reassigning an owner drops the previous value first. Returning a value
transfers ownership to the caller. Both argv accessors return owned
copies, including an allocated empty string for an absent argument.

A `?` or `??` expression may select between a borrowed value and an owned
one. The result carries per-path ownership: the owned path is released by
whoever receives the result, the borrowed path is not.

### Where values are dropped

Every scope drops what it owns on every exit:

- a function or closure body, whether it returns with `^` or falls off its
  end;
- a `?` / `??` arm and a loop body, at its closing brace (a loop body once
  per iteration);
- a bare block.

A value that becomes the result of its construct is not dropped there: an
arm whose value is the match's value hands it to the join, and a body
whose final expression is an owned binding returns it. When the
construct's value is discarded (a statement-level match), what its arms
produced is dropped.

A closure body is its own scope. It drops the values it creates and never
the enclosing frame's.

A **value block** — a `{ … }` whose value something takes: a `:` binding,
an `=`, a call argument, a `^` — is the exception on one side only. Its
value may view what the block bound (`{ : String s … ( string_data s ) }`),
so what it bound is dropped where the enclosing scope ends, not at the
block's `}`. (A block bound to a number or a flag, `: i n { … }`, cannot
hand out a view: it is a scope of its own and drops at its `}`.) The
block's *names* do end at its `}`: a binding the block made cannot be
named after it.

```nurl expect-error="was bound inside the value block"
$ `stdlib/core/string.nu`
: String e { : String t ( string_from `inner` ) ( string_from `copy` ) }
( nurl_println ( string_data t ) )   // t was the block's own
```

Because the block's binding lives on, it keeps its name to itself for the
rest of the scope: where it has the name of an outer binding, that outer
binding cannot be named after the block either. Give the block's binding
a name of its own. (This second refusal is nurlc's, not the memory
model's: the model has no shadowing at all — every binder there is fresh —
so it has nothing to say about which of two same-named bindings a name
means. Lexical resolution here, the outer binding being nameable again
after the block, is agora #618.)

```nurl expect-error="Give the block's binding another name"
$ `stdlib/core/string.nu`
: ~ String s ( string_from `outer` )
: String e { : String s ( string_from `inner` ) ( string_from `copy` ) }
( nurl_println ( string_data s ) )   // not the outer s, and not allowed to be the block's
```

A `:` of that name made after the block is a binding of its own and is
what the name means from there on (`: String s { : String s … s }` binds
the block's value to a new `s`).

A `:` binding (not a `: ~` one) of a block that ends in a binding the
block made (`: String e { : String s … s }`) holds that binding's value as
`: e s` would: handed to a `sink` or handed back by `^ e`, the value goes
with it and is released once, by whoever holds it last.

A scope drops its values newest first, in the reverse of the order they
were bound in, as Rust and C++ do. A value made from a view of another —
a struct holding `( string_data s )`, a `Slice` of a Vec — is bound after
its source, so it is dropped before it, and a destructor that reads the
view reads it while it is good (§2.14).

### Temporaries

An allocating call used directly as another call's argument is a
**temporary**. It is dropped right after that call, unless the callee
keeps it (a `sink` parameter, or a parameter the callee stores into an
aggregate or container) or hands it back, in which case it leaves with
the result:

<!-- doctest-prelude
$ `stdlib/core/string.nu`
: Resp { i status }
@ takes String s → i { ^ ( string_len s ) }
: Resp resp @ Resp { 200 }
-->
```nurl
( nurl_eprint ( nurl_str_int . resp status ) )   // released after the call
: i n ( takes ( string_from `x` ) )              // likewise
```

A callee whose result may view the temporary — `( string_data ( mk ) )`,
a helper handing back a view of its parameter, a closure over it — leaves
it to the call further out that uses the view: it is released once that
call returns something that cannot point into it (a number, a value of
its own) and keeps nothing of it. A view kept past that point — bound,
returned, assigned, stored, or taken by a join — would leave the
temporary owned by nothing, and is rejected; bind the argument to a name
first, and the view borrows from the binding (agora #138, h378–h381):

<!-- doctest-prelude
$ `stdlib/core/string.nu`
@ mk → String { ^ ( string_from `a string long enough to own a heap buffer` ) }
-->
```nurl expect-error="may view its argument"
: s v ( string_data ( mk ) )               // rejected: nothing would own the String
( nurl_println v )
```

<!-- doctest-prelude
$ `stdlib/core/string.nu`
@ mk → String { ^ ( string_from `a string long enough to own a heap buffer` ) }
-->
```nurl
: String t ( mk )
: s v ( string_data t )                    // a view of `t`, until `t`'s scope ends
( nurl_println v )
( nurl_println ( string_data ( mk ) ) )    // the String is released after the println
```

### Explicit early release

A release call on an owned binding is allowed and moves the value: the
binding is consumed and its drop does not run again.

```nurl
$ `stdlib/core/string.nu`

: String s ( string_from `x` )
: i n ( string_len s )
( string_free s )      // redundant: s is dropped right here anyway
^ n
```

When such a call sits at the tail of its scope it is redundant, and
`--lint` reports it as `[redundant-free]`. An earlier release (more code
follows it) is legitimate; it lowers peak memory.

### Module globals

A mutable global whose type owns something — a `String`, a `Vec`, a
struct of them, an option, a closure, a library handle — owns its value
the way an `inout` parameter's caller does:

- it starts as the zero value, which drops as nothing;
- an assignment to it, or to one of its fields, drops what it replaces,
  and an owned value assigned to it moves in;
- a read borrows: `: T v g` is a view, `( f g )` lends it.

Every thread can reach a global, so only an `unsafe` function reads or
writes one that owns something: it vouches that no other thread replaces
the value while it is in use (a lock held, one thread only). The rest of
the program calls safe accessors around it. A zero `Vec` or handle holds
nothing to use yet, so a global that is filled on first use keeps a flag
beside it:

```nurl
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: ~ ( Vec String ) g_names 0
: ~ b g_names_made F

unsafe @ name_add s n → v {
    ? ! g_names_made { = g_names ( vec_new [String] ) = g_names_made T } {}
    ( vec_push [String] g_names ( string_from n ) )
}
```

A global that never changes (no `~`) is its first value for the whole
run, so it may not start as zero bytes that are not a value of its type:
`: ( Vec i ) g 0` would stay a null control block, and a push through it
would write through null (AGORA-987). Make it mutable and fill it as
above, or set it at start.

A value that is there or not is an option global (`: ~ ?Model g_model 0`,
zero is `F`): `= g_model @ ?Model { F }` lets the old one go.
`( mem_addr g )` (`unsafe`) is a `*T` to any mutable global: a struct
global's fields for an `unsafe` helper, or an address a foreign call or
an atomic operation writes through. It also takes an `inout` parameter,
whose place is the caller's for the call (`mem_replace` is built on it). A raw-string global (`: ~ s g ```)
owns its text, as a mutable string binding does: a fresh string assigned
to it — from a call that hands it over on every path, or on this call
only (its guard slot says so, h202) — is released by the next assignment.
That release can free the text under a reader in another thread, so only
an `unsafe` function hands a string global a string to own (h273); in
safe code it holds literals.

A global of plain scalars needs no `unsafe`: an integer, bool, float or
`s` global is read and written with relaxed atomics, so threads racing on
it see whole values (a race on a plain load and store is undefined
behaviour). Relaxed means a load may return a value that no order of the
threads' steps explains; memory safety does not depend on which, and the
proof takes every value (`formal/CLAIM.md`, A3.6, *Scalar globals and
relaxed atomics*). A program that needs an order between such accesses
uses an `Atomic` or a lock. A struct or option global of plain values is more than one
word, which no atomic access covers, so it is `unsafe`-only like an
owning one (h272).

State that every thread shares and safe code reaches lives in a global
**set at start** instead: `: ( Locked T ) g ( make )` calls `make`, a
function of no arguments, once before `main`, and nothing writes `g`
afterwards. Its type must synchronise itself — the standard library's
`( Locked T )`, `( Arc T )`, `( Channel T )`, `Mutex`, `Cond` or
`Semaphore`, not a type of the program's own that took one of those
names — a `( Vec T )` pushed from two threads through it would race, so
it is rejected (h263). And every thread reads the one value, so it is
shared as a handle a thread's closure captured is (§6.5): what a
`Locked` or a `Channel` holds must be Send, an `Arc`'s payload Sync.
`: ( Locked ( Rc i ) ) g ( make )` is refused — two threads copying the
`Rc` out would race on its count (agora #639). A read borrows the
handle; `: ( Locked T ) h g`, a struct field or a `^ g` clone it, so the
global is never moved or dropped.

### Parameter passing conventions

A parameter has one of three conventions:

| Convention | Spelling | Meaning |
|---|---|---|
| `in` | default (may be written) | an immutable borrow; a struct argument is copied into the callee's frame |
| `inout` | `inout T x` | an exclusive mutable borrow; passed by address |
| `sink` | `sink T x` | the callee takes ownership; the caller's binding is consumed |

**`inout`.** The argument must be a mutable (`: ~`) binding or a field of
one (`. obj field`), or a field through a pointer (`. p field` with `p` a
`*S` binding or parameter: the pointer is not reassigned, the memory it
points to is written), and the callee's writes land in the caller's storage.
A value assigned through an `inout` parameter replaces the caller's and
drops what it overwrites — a `String`, a `Vec`, a struct, and an option or
a result that owns something alike (h199). What is assigned becomes the
caller's: a local the callee owns moves over (its own drop no longer runs,
h200), and a parameter the callee only borrows is copied in, since its
caller still owns it (h201). A field the callee hands to a consumer, or
takes with `mem_take`, is emptied in the caller's struct, so nothing is
released twice. Reassigning an `inout` raw string (`s`) is an error, because the
callee cannot know whether the caller's old string is owned.

```nurl
: Counter { i n i max }
@ bump inout Counter c → v { = . c n + . c n 1 }
: ~ Counter c @ Counter { 0 10 }
( bump c )                       // c.n is now 1 in the caller
```

**`sink`.** The callee owns the argument and drops it unless it moves it
on (returns it, stores it, passes it to another `sink`). Using the
caller's binding afterwards is a use-after-move.

```nurl
$ `stdlib/core/vec.nu`

@ give_away sink ( Vec i ) g → v {}   // g is dropped here, by the callee
: ( Vec i ) xs ( vec_new [i] )
( give_away xs )                       // xs is consumed
```

**Inferred `sink`.** A parameter does not have to be spelled `sink` to be
one. If the body consumes it (releases it, stores it in an owner, passes
it — or one of its fields, or its payload — to another `sink` position)
or returns it as the owner of a value of its own (beside a fresh value
in one literal, say, or taken over on another path),
the parameter is a `sink` for every caller (a function that takes a
field of its parameter owns the rest of it, and drops it on the way out):

```nurl expect-error="'xs' is used after it was moved"
$ `stdlib/core/vec.nu`

@ dispose ( Vec i ) xs → v { ( vec_free [i] xs ) }   // param 0 is a sink
: ( Vec i ) xs ( vec_new [i] )
( dispose xs ) ( dispose xs )                          // use-after-move at the second call
```

Inference is decided after the whole module is compiled, so the order in
which functions are defined never changes the result. A function's name
and return type are never evidence of consumption. A destructor that
releases raw memory declares its consuming parameter explicitly.

**Closure parameters** are always borrowed (§7.5).

**Methods.** A method call is a call of the impl its receiver's type
selects, and the conventions above, declared or inferred, are that
impl's. A call through a trait object (`%Trait`) reaches whichever impl
the object holds, so every impl of the method must take each parameter
the same way: an impl that keeps an argument while another only reads it
is an error at the call (declare the parameter `sink` in the trait, or
keep a copy), and an impl may not keep its receiver, which the object
only lends. A raw-pointer parameter (`*T`) hands nothing over: storing it
is the raw code's business.

**Raw strings.** A raw string (`s`) parameter of safe code is a `sink`
only when it is declared one — never inferred: a function that hands its
borrowed `s` parameter on to a consumer (`string_adopt`, another `sink
s`) hands over a copy, and its caller keeps, and later frees, its own
string. A declared `sink s` parameter is the callee's own string, exactly
like a local bound to a fresh one: released on every way out unless it
moves on (returned, handed to another `sink`, adopted as a `String`), and
its views end with it. The caller of a `sink s` hands over a string it
owns — its own binding's (which then leaves the binding) or a fresh
temporary — and a copy of anything else: a literal, a view of a `String`,
a borrowed parameter, a field, a result a callee lent, or a result owned
on only some paths (decided per call, at run time). So no callee ever
adopts or frees memory it was only shown, and nothing is released by
hand. (`unsafe` code and the standard library manage a raw `sink s` by
hand, and their consuming parameters are still inferred.) A generic's
`sink A` made at `A = s` is not a declared `sink s`: the template takes
over an `A`, and an `s` is a view, as a `( Vec s )` holds views. So
`( pair_new [s i] `key` 1 )` gives a `( Pair s i )` that borrows its
string, and the caller hands it no copy (AGORA-1028).

One implementation limit remains: an owned slice, or a struct whose
literal gave it one, cannot be passed to an explicit `sink` parameter —
wrap it in a `Vec`.

## 2. The ownership rules

The rules below are checked on every compile. A violation is an `error:`
that stops the build, and every violation in a run is reported.

The ownership engine checks them. It reads the program lowered to the
core IR (docs/dev/CORE_IR.md), function by function, each call against
its callee's summary, and it answers codegen where a value is moved,
lent or copied (whether a call takes an argument over, whether a result
is the caller's own, whether a closure read out of a container is copied).
A function that may use raw memory is also walked by the borrow walk,
whose tables give the engine that function's summary. `nurlc
--walk-decides` lets the borrow walk decide alone, as nurlc did before
the engine became the default (AGORA-877); the two refuse the same
unsafe programs, word their findings differently, and the engine accepts
a few memory-safe ones the walk refused.

`--no-borrowck` is deprecated and prints a warning: a program compiled
without the checker is not held to the rules, so nothing guarantees it is
memory-safe. A correct program the rules reject is a bug worth reporting.

The rules' core — owned `Vec` trees, moves and drop flags, `sink`,
`inout`, borrows and views, reallocation, and calls checked against
function summaries — is proven sound in Lean
([`formal/`](../formal/README.md), phase A1): a well-typed core program
never touches freed or out-of-bounds memory. Phase A2 adds structs and
enums, closures and trait objects with their captures, panics with
unwinding and `recover`, the drop journal, and leak freedom
(`A2.memory_safe`, `A2.no_leak_end`, `A2.no_leak_panic`). Phase A3 adds
threads, `Arc`, `Locked` / `Mutex`, `RwLocked` and `% Frozen` / `% NotSend`
guards, `Atomic`, channels, `SendCheck` library handles, closures and
trait objects across threads, module globals, and data-race freedom
(`A3.claim`, `A3.claim_made`, and in full `A3.claim_full`, `A3.claim_made_full`). [`formal/RULES.md`](../formal/RULES.md)
gives the formal rule for each rule below.

### 2.1 Moves — use after move

An owned value moves out of a binding when it is:

- passed to a `sink` parameter (explicit or inferred),
- stored into an aggregate literal, an Option, a container or a field,
- sent through a channel,
- returned,
- copied into another immutable binding (§2.2),
- captured by a closure that runs on another thread or fiber.

Reading the binding afterwards is an error:

```text
error: 'v' is used after it was moved: at line N it was handed to 'f', which
       takes it over.
```

Rebinding the name (`:` or `=`) makes it usable again.

A value moved on only **some** paths is *maybe-moved*. Reading it is an
error too, because on the path that moved it the read touches released
memory:

```text
error: 'x' is used after it was moved on some paths.
```

The analysis follows the program's paths:

- `break` and `continue` end their path: a value released before a
  `break` is still readable after the loop on the other paths;
- a binding declared in a loop body, the foreach element included, is a
  fresh binding in every iteration;
- a closure that releases a capture does so when it runs, so the capture
  is maybe-moved after the closure's first invocation;
- a module-level global is not tracked, since any call may reassign it.

Within one call the arguments run in order, and a move one of them makes
counts for the others. No other argument may hand the callee the moved
binding or a view of it — `( f m m )` with a `sink` and a borrowed
parameter, `( f ( string_data s ) ( eat s ) )` — and none may read it at
all after an earlier argument released it as it ran (`( g ( eat s )
( string_len s ) )`). A plain scalar computed from it before the callee
takes it is fine: `( take s + ( string_len s ) 1 )`.

```text
error: 'm' is moved by argument 1 of 'f' and also used by argument 2
```

A value with nothing to release (a struct of scalars, an enum of unit
variants) is copied, never moved.

A field moves the same way. `( take . h buf )`, where `take`'s parameter
is a `sink`, takes the field's value and leaves the field empty where it
lives. Until the field is given a value again (`= . h buf …`), these are
errors:

- reading `. h buf`, or a field under it — handing it back (`^ . h buf`)
  or building a literal of it (`@ Holder { . h buf }`) too;
- binding it;
- handing `h` on whole (to a call, into a store, or out of a `^`);
- leaving the function while `h` is an `inout` parameter: every exit
  hands it back to the caller whole, so the field needs a value first.
  A panic is an exit too, which a `recover`ing caller lives through: so,
  for an `inout` `h`, is a call that may panic before the refill, and so is
  the release of a value whose `% Drop` may panic (a temporary, a scope's
  end, a `=` over the old value). That includes a closure whose
  environment holds such a value, taken over by the call that made it.
  Whether a call may panic is answered over the whole module: by what the
  function called does, and everything it calls in turn. A call of one that
  cannot panic may stand between the take and the refill, in the same
  statement as the take too (`( add ( take . h buf ) ( next k ) )`). A call
  through a closure value or a trait object counts as one that may.

A store gives the field its value after the calls on its right-hand side
have run. So one statement may hand the field to a `sink` and store what
comes back, `= . h buf ( rebuild . h buf )` (for an `inout` `h`, where
`rebuild` cannot panic: the field is gone while it runs). And a call there
that reads a field taken earlier reads it empty, and is an error like any
other read: `( take . h buf )` then `= . h buf ( grow . h buf )`.

The struct's other fields stay usable, and its own drop at the end of its
scope releases what is left. A field taken on only some paths is
maybe-moved, as a binding is, and so is one a loop's body took, at the
head of the next round and after the loop (for a struct bound before the
loop; one the body declares is fresh every round).

Some routes to a taken field are not refused yet (agora #280's open part,
listed with the known issues): a path under or over the taken one, the
struct handed on whole through a join or a value block, closures, and a
few others. Give the field a value right after the take to stay clear
of them.

```text
error: use of moved field '. h buf' — it was taken at line N by take, …
error: use of partly moved value 'h' — its field '. h buf' was taken at
       line N by take, …
```

### 2.1b Releasing what the compiler releases

Inside an `unsafe` function, `nurl_free` on a binding the compiler already
drops (an owned string, slice, `Drop` value or owning struct) would free
it twice, and is an error:

```text
error: 'piece' is auto-dropped at the end of its scope, so freeing it
       here frees it twice - delete this call
```

The rule recognises the binding through casts (`( nurl_free # s piece )`)
and applies inside closure bodies too. Only memory the compiler does not
track (a raw `nurl_alloc` block, a pointer from foreign code) is released
with `nurl_free`.

### 2.2 Second names

A value can acquire a second name in several ways. Each one is decided
the same way: an owner moves, a borrow is copied.

- `: ( Vec i ) b a` moves `a` into `b` when `a` owns its value; `a` is
  then dead.
- `: ~ ( Vec i ) cur a` is a *cursor*: a mutable working binding that
  borrows `a` (§7.6).
- `= b a` moves an owner and copies a borrow, like `:`. The move is made
  where the line runs — `b` takes the value and `a` holds nothing until
  it is given a new one — so it holds on every path and in every round
  of a loop: `= t a  = a b  = b t` rotates three owners however often it
  runs. An owned slice moves the same way (`= ys zs` leaves `zs` empty).
  A binding that owns its value on some paths only (a fresh value on
  one, a borrow on another) cannot be handed over by name: give it a
  value of its own on every path, or hand over a copy. Given a parameter
  the caller keeps (`= r p`), `r` is a borrow of `p` from there on, as
  `: ~ ( Vec i ) r p` is: it owns none of the value, so a loop over it
  cannot move its elements out (§2.5).
- A `?` / `??` that selects one of several bindings
  (`: ( Vec i ) chosen ? flag a ( make )`) moves the selected owner on the
  paths that select it. The other paths keep their own owners.
- A call whose callee takes one of its arguments over to return it takes
  that argument as `sink` (§1), so the caller's binding is consumed rather
  than aliased. A callee that only hands an `in` argument back — `^ p`, or
  a literal or option payload that names it whole (§7.6), or such a
  literal bound by `:` only to be handed back (`: K k @ K { p }  ^ k`) —
  lends it: the caller keeps its binding, and the result borrows from it,
  so the result cannot outlive it.

So two live names can never both own one buffer.

### 2.3 Stack references must not escape

A closure that captures a `: ~` mutable multi-field struct, or any `: ~`
binding that it assigns or hands to an `inout` parameter (h298), captures
it by pointer into the enclosing frame
(a callback can count into its caller's binding; `recover \ → v { = out
( f ) }` hands a result out). Such a value is a *stack reference* and
must not outlive that frame. The checker tracks the scope depth a stack
reference points into, through bindings, assignments, field stores,
aggregate and closure literals, and `?` / `??` joins. An escape is an
error when a stack reference reaches:

- a `^` return,
- a container (`vec_push`, `vec_insert`, `vec_set`), or a call that
  detaches it: a thread or a fiber (`thread_spawn`, `thread_spawn_owned`,
  `spawn`, `spawn_owned`, `spawn_joinable`) or `signal_install`
  (h503–h505),
- an assignment into a binding of a longer-lived scope, or into an
  `inout` parameter or a field of one: storage the caller holds
  (AGORA-1001).

```text
error: returning a value that references a stack binding by pointer
         - it dangles after this function returns
         (move the captured data to a heap-backed handle)
```

Closures that capture by value (an immutable `:` capture, a binding the
closure only reads) never escape this way. A
counter that must outlive the frame, or be shared with a thread, is an
`Atomic` or a `Locked` (std/atomic.nu, std/thread.nu).

### 2.4 Exclusive access for `inout` arguments

An `inout` argument is an exclusive mutable borrow for the duration of
its call. Passing the same binding again in the same call, as another
`inout` or as an ordinary argument, is an error:

<!-- doctest-prelude
: Counter { i n i max }
@ swap_counters inout Counter a inout Counter b → v { : i t . a n = . a n . b n = . b n t }
: ~ Counter c @ Counter { 3 10 }
-->
```nurl expect-error="'c' is both mutably borrowed"
( swap_counters c c )    // error: 'c' is both mutably borrowed
                         //        and aliased by another argument
```

Reads of the binding inside other arguments (`( grow v ( vec_len v ) )`)
are evaluated before the call runs and are allowed. So is a part of the
binding read for the call (`( mv m . m xd )`) where the callee, by its
summary, gives that part no new value and moves or releases nothing in it
or above it — `mv` writing only `. m tag`: nothing the call does ends what
the part holds. A callee that may replace `. m xd`, or all of `m`, is
refused that call.

A binding that does not own its value — a `: ~` copy of a parameter
(`: ~ T c p`) or of another binding (a cursor, `: ~ T cur root`), a field
read (`: ~ T h . o h`), what a call lends (`: ~ T s ( arc_get [T] a )`) —
shares that value: it owns none of it. It may be changed in place, and a
field assigned in this function leaves the old value to the owner; but it
may not be passed `inout` to a function that gives that parameter, or an
owned field of it, a new value (directly or through a function it calls):
the callee would release what the owner still holds, and the owner would
read and drop it again (h295, h367–h369). The check follows every path: a
binding that borrows on one of them is refused. `: ~ T c ( mem_dup p )` is
a value of its own, and so is one given a fresh value (`= cur ( vec_new )`)
before the call, or a match's payload bound out of the match (`: ~ T x ??
r { T v → v … }`). A copy of a value with a `% Drop` of its own, taken from
a local that owns it outright (a `let`, a `sink` parameter), holds that
local's drop: such a call makes it the owner, and the local is moved there
— reading it afterwards is a use of a moved value (h370). Such a call in
a loop, or in an arm met by a path where the copy took over already,
takes over again: on every path it is then the owner and the local is
moved. That holds only while no other move of the local has ended the
copy's borrow of it (AGORA-1228).

The same holds for any argument a callee may change, `inout` or not —
what its summary says it mutates, reallocates or drops elements of: that
container cannot also reach the call through another argument, as the
same owner or as a view or borrow of it. Inside the callee the two names
are unrelated, so the change would leave the other one dangling — a
function that grows `v` and then reads `s`, called as
`( grow_then_read v ( slice_from_vec [i] v ) )`, reads freed memory. The
message names both arguments; take a copy, or split the call.

One argument can be such a pair too. A struct whose field views another of
its fields — `. a idx` holding views of the Strings in `. a arena` —
handed whole to a callee that may drop, replace or move what `. a arena`
holds (clear it, pop it, grow one of its Strings), directly, through a
function that hands it on, or to a `sink` parameter: inside the callee the
two fields of the parameter are unrelated, so a read of `. p idx` after
`( vec_clear . p arena )` reads freed memory. The call is refused
(AGORA-606). A callee that only reads, or pushes into the arena (its
Strings stay where they are), is not. Make the change outside the call
and take the views again after it, or store views that own their data.

Such a value takes those views with it when it moves into a struct's
field (`@ P { o 0 }`): the struct is tied to the field at its new place,
so growing `. . p s buf` ends the view, as growing `. o buf` did. A
literal written as an argument that holds an owner and a view of it
(`( use @ S { sv b } )`), or such a value, is refused where the callee
may grow, clear or replace what the view points into (AGORA-563). Pushed
into a container, it is followed there: a value taken back out (popped,
matched) views its own fields again, so growing the field then ends the
view. The refusals are inside the formal claim. Accepting such a move, and
the views read at the new place, is not yet: `formal/CLAIM.md` lists it
under "Outside A2".

### 2.5 Iterator invalidation

A foreach loop `~ x xs { … }` borrows `xs` for its body. Mutating `xs`
inside the body is an error:

<!-- doctest-prelude
$ `stdlib/core/vec.nu`
: ~ ( Vec i ) xs ( vec_new [i] )
-->
```nurl expect-error="cannot mutate 'xs'"
~ x xs { ( vec_push [i] xs x ) }   // error: cannot mutate 'xs'
                                   //        while iterating over it
```

This covers the stdlib mutators (`vec_push`, `vec_insert`, `vec_remove`,
`vec_pop`, `vec_clear`, `vec_set`, `vec_reserve`, `vec_extend`,
`vec_free`, `vec_swap`, `vec_reverse`, …), an `inout` argument naming the
container, and any function that mutates the container passed to it or
takes it (`sink`), wherever that function is defined. Giving the
container a new value in the body (`= xs …`; for `~ x . r xs`, also `=
. r xs …` or `= r …`) is an error too, and so is running a closure there
that assigns it or hands it to such a function (h416–h420). A counter loop (`~ < k n { … }`)
borrows nothing, so `vec_set xs k v` inside it is allowed.

The element `x` is a part of `xs` (§2.10), so what ends `xs`'s elements
ends `x`, by whatever route: a `vec_clear`, `vec_pop` or `vec_set`
through an alias or a cursor of `xs`, a function or a closure that drops
its elements, `xs` handed to a `sink` or given a new value — and, for a
loop over a borrowed element or field, the same change to what that is
in. Reading `x` after such a change is an error, and so is going on to the
loop's next element, which the loop reads from that storage: leave the
loop with `break` right after the change, or make the change after the
loop. A change made through `x` itself — a borrow or a copy of it, or a
borrow of its field — drops `x`'s own elements, not `x`. `xs` growing, or `x`'s own
buffer growing, does not end `x`. A `~ cond` loop reads its condition
again at every round: a borrow the condition reads that the body ended is
refused there too.

```nurl expect-error="the loop's container was changed while the loop walks it" expect-error="'x' borrows from an element of 't', which ended"
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ ( Vec String ) t ( vec_new [String] )
( vec_push [String] t ( string_from `a heap string` ) )
: ~ ( Vec String ) cur t
~ x t {                                // error: the loop's container was
                                       //        changed while the loop walks it
                                       //        (reported at its closing brace)
    ( vec_clear [String] cur )         // drops t's elements, x among them
    ( nurl_println ( string_data x ) )  // error: 'x' borrows from an element
                                       //        of 't', which ended at line N …
}
```

The loop reads each element through `xs`'s storage, so its borrow also
covers a change that reaches `xs` by another route (agora #493): growing
it through an alias or a cursor (`: ~ ( Vec T ) cur xs`, then `( vec_push
[T] cur … )`), through a function handed one, or through a closure that
grows it moves the buffer the loop walks. `x` stays readable — its handle
survives the move — but going on to the next element is an error. Leave
the loop with `break` right after the growth, grow after the loop, or walk
by index (`~ < k ( vec_len [T] xs ) { … ( vec_at [T] xs k ) … }`). This
covers a container the loop names as an owner, a field path of one, or a
copy of its handle; one lent out of another container (a borrowed row) is
agora #580.

A view element — `~ v ws` over a `( Vec s )`, or over structs of views —
is a copy of a view `ws` holds: it borrows what that view points into, as
`: s v ( vec_at [s] ws k )` does. Reading it after that source grew, was
released or was given a new value in the body is an error — in the same
round, and in every later one, whose element is a copy of a view that
ended (agora #492).

Moving `x` out — `( string_free x )`, handing it to a `sink` parameter —
takes that element out of `xs`: its slot is left empty, and `xs` does not
release it again. That is allowed, and it ends the borrows of `xs`'s
elements taken before, as `vec_remove` does (agora #490); the loop goes
on. Storing `x` into another owner (`( vec_push [T] ys x )`, a struct
literal) copies it and ends nothing.

#### A loop that moves its elements out

Handing the element to a call that takes it (a `sink`, `string_free`,
`vec_free`), or a field of it, moves it out of the container: its slot is
left empty, and an empty slot is no value. A later read of an `Rc`, a
`Deque` or a `HashMap` element would go through a null block, and a push
into an emptied `String` or `Vec` would store through a null pointer. So
nothing may look at the container again, and the loop **takes over** what
it iterates:

- The container must be the function's own: a local it bound or a `sink`
  parameter, whole or a field of it — or an enclosing loop's element, when
  that loop took its own container over. For a borrowed or `inout`
  parameter, a capture, a global, another binding's borrow or what a call
  lent, the loop is refused where the element is moved out: the holder
  would get it back with emptied elements.
- Where the loop starts, every borrow of the container ends: a second
  name, a view of an element, a closure that captured it.
- Inside the loop only the loop itself looks at the container; a read of
  it in the body is an error.
- After the loop the container is moved. What is left of it is released
  where its scope ends; giving it a new value (`= xs …`) makes it usable
  again. A field of a struct is taken, as by a `sink` (§2.1): the struct
  cannot be handed on whole until the field has a value again.

```nurl expect-error="'xs' is used after it was moved"
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ( Vec String ) xs ( vec_new [String] )
( vec_push [String] xs ( string_from `a heap string` ) )
~ x xs { ( string_free x ) }            // the loop takes xs over
~ y xs { ( string_push_str y `more` ) }  // error: 'xs' is used after it was moved
```

To keep the container, hand the call a copy of the element, `( mem_dup x
)`. To empty a container the function does not own, make it the function's
own first: take it as a `sink` parameter, or take a field with a sink and
give the field a new value, and loop over what was taken.

A store keeps a copy of the element, and moves nothing: a struct literal's
field, a container's `vec_push`, a `( dyn Trait x )` box. Such a loop takes
nothing over, the element can be read after the store, and the container
is whole after the loop — over a borrowed parameter too.

### 2.6 Loop-carried moves

A loop body runs more than once. A binding that existed before the loop
and is consumed in the body, without being rebound before the next
iteration, is moved when the next iteration reads it:

```nurl expect-error="'xs' is used after it was moved on some paths"
$ `stdlib/core/vec.nu`

: ( Vec i ) xs ( vec_new [i] )
: ~ i k 0
~ < k 3 { ( vec_free [i] xs ) = k + k 1 }   // error: 'xs' is used after it was moved on some paths
```

Three shapes are fresh in every iteration and are allowed: consuming the
foreach element, consuming a binding declared in the body, and consuming
an outer binding that the body rebinds before its next read.

### 2.7 Escape through a callee

A function that stores a parameter in a container or hands it to a thread
makes that parameter *escaping*. Passing a stack reference (§2.3) to an
escaping parameter is an error, as is passing it on to another function's
escaping parameter, at any depth:

<!-- doctest-prelude
$ `stdlib/std/thread.nu`
: Counter { i n i max }
-->
```nurl expect-error="references a stack binding"
@ detach ( @ v ) cb → v { ( thread_spawn cb ) }   // param 0 escapes
: ~ Counter c @ Counter { 0 10 }
: ( @ v ) f \ → v { = . c n + . c n 1 }          // captures a `: ~` struct by pointer
( detach f )   // error: passing a value that references a stack binding
               //        by pointer to 'detach' - it escapes …
```

Passing a field of a stack reference counts the same. A parameter the
callee only reads or invokes does not escape. Summaries are final only
after the whole module is compiled, so forward and generic callees are
judged the same as functions defined above the call.

### 2.8 Escape through a return

A function that returns one of its parameters hands a stack reference
straight back. The result of such a call carries the reference, so the
rules of §2.3 and §2.7 apply to it:

<!-- doctest-prelude
: Counter { i n i max }
-->
```nurl expect-error="references a stack binding"
@ id ( @ v ) cb → ( @ v ) { ^ cb }
@ make → ( @ v ) {
    : ~ Counter c @ Counter { 0 10 }
    : ( @ v ) f \ → v { = . c n + . c n 1 }
    ^ ( id f )              // error: returning a value that references
                            //        a stack binding by pointer …
}
```

A parameter can leave through a struct field (at any depth), a closure's
captured environment, a local binding, another function that returns it,
or one arm of a join; all count. A function that takes a reference and
returns a fresh value is not a passthrough.

### 2.9 `--strict-borrowck`

`--strict-borrowck` adds three audit checks on top of the rules:

1. an `inout` binding read by a sibling argument in any form (a field
   read, a read nested in another call), not only as a bare name;
2. a raw pointer taken with `# *T` from an owned binding that may outlive
   the binding's drop;
3. consuming a binding whose value may have passed to another name on
   some path.

These checks flag code that is safe, so they are off by default. The
guarantee of §6.2 does not depend on them.

### 2.10 Views end when their source may reallocate

`( string_data s )` and `( vec_data v )` return a *view*: a pointer into
the container's buffer. A view ends when its source is mutated in a way
that may reallocate (`vec_push`, `vec_extend`, `vec_reserve`, …) or is
released, moved or reassigned. Reading a view after that is an error:

```nurl expect-error="'p' uses a view of 't', which ended"
$ `stdlib/core/string.nu`

: ~ String t ( string_from `a heap string` )
: s p ( string_data t )
( string_push_str t `, grown` ) // may reallocate
( nurl_println p )              // error: 'p' uses a view of 't', which ended
                                //        at line N — it was passed to
                                //        'string_push_str', which may move
                                //        or free its buffer
```

Fetch the view again after the mutation. A view stays a view wherever it
goes: held in a `Slice` (`slice_from_vec`, `slice_of_str`, a CSV cell
from `csv_table_view`), a struct, an Option or a container, captured by a
closure, stored in a global or returned from a function, it is still a
view of its source and ends with it. Handed to a function that stores it
into another of its arguments — the first, or one passed `inout`,
wherever it sits (`( add h ( slice_from_vec [f] v ) )` with `add` pushing
the slice into `. h fs`) — it makes that argument's value hold the view,
as a `vec_push` written in place would. That argument may be a value lent
out of a binding and written in place — `( add ( vec_at hs 0 ) (
slice_from_vec [f] v ) )`, a field of one, a `??` payload, a join of them
— and the element of `hs` it is then holds the view, as a binding of it
would. So does a function handed an
owner beside such an argument that leaves the argument viewing the
owner's own storage (`= w @ W { ( string_data src ) }`, `src` a
`String` parameter): the caller's argument then holds a view of what it
passed there, which must outlive it, and a temporary passed there is
refused — it is released when the statement ends. The rule applies in `unsafe`
code too, because it is decided from the program text, not from the
capacity at run time. A mutation inside one `?` arm does not end a view
in the other arm, and a function that mutates the container passed to it
ends views exactly as an inline mutation does, wherever it is defined.
That holds for an element's buffer too: a function that grows an element
of its parameter through a handle it read out of it (`: ( Vec u ) e (
vec_at p 0 )`, then `( vec_push [u] e 1 )`) ends, at the call, the
caller's views into that element's buffer, as the same push written in
place does; its handles of the elements stay.

The same holds wherever the element comes from. A value lent out of a
binding and handed straight to a callee that grows or clears it — an
element of an element (`( vec_reserve [u] ( vec_at ( vec_at w 0 ) 0 ) n
)`), a `?` join or a value block of lends, a field of a call's result, an
accessor or a forwarder of your own, also one defined below — ends the
views into that element as the same call on a binding of it does, also
inside a closure. A function that hands its parameter's element on to a
callee that drops or moves what it holds — through an element of an
element, a `??` payload of a nested lend, a local bound to one, or a
generic function's closure parameter — ends, at its own call, the
caller's views into that element.

What such a call moves is that element's buffer, and nothing else of the
container. A view of the container's own block — a `Slice` of the `Vec`
— stays, and so does a view of another element named by a number literal,
of a `Vec` of Strings or `Vec`s that a local binding of the function owns:
`: s d1 ( string_data ( vec_at vs 1 ) )` outlives `( string_push_str (
vec_at vs 0 ) … )`. Out of a parameter, or out of a `Vec` of structs, the
view of another element ends as the grown element's does. So it does when
a function of your own stands between: the view taken through one
(`( idv ( vec_at vs 1 ) )`), the element grown by one (`( grow ( vec_at vs
0 ) )`), or another binding in the view's expression. Only the library's
own forms keep it — `vec_at`, under `string_data`, `string_bytes` or
`slice_from_vec`, and the library's push, set or truncation through `(
vec_at vs K )` — because that is the shape the formal model types
(`RhsT.atIdx`, AGORA-1037): a call is a boundary that keeps no index. An index that is not a literal, or two different
literals for one container on one line, names no element the checker can
tell apart, and that view ends. Any change that may reorder the
container, or what an index of it names, between the view and the call
ends the "that element alone" knowledge: a `vec_swap`, a closure that
runs, a call of a function that may change it, or such a change on one
path of a join or in an earlier round of a loop. The view of the grown
element itself always ends (AGORA-374).

A function of your own that hands back a value it read out of its
parameter lends it, however the value was reached on the way out: an
element read through a `Slice` the function built over its `Vec`
parameter (`: ( Slice S ) sl ( slice_from_vec [S] va )`, then `^ (
slice_at [S] sl 0 )`), one read through the view field of a struct of
views or through a local struct holding such a view, a field of a call's
result (`^ . ( vec_at [S] va 0 ) name`), a bare `s` view of a `??`
payload that a value join yields (`^ ?? ( vec_get [String] p 0 ) { T e →
( string_data e ) … }`), or a binding of any of them. The caller's
result borrows the argument behind the view — clearing the `Vec` and
then reading the result is refused — wherever the function is defined
(agora #594, #590, #596, #578).

A `~ x xs` loop's element is a part of `xs`, as an element `( vec_at xs k
)` lends is. A view of its own storage (`( string_data x )`, a field of
it, a Slice of a Vec element, an element read out of it), or a borrow of
it, ends when `xs` is released, moved or given a new value, when its
elements are dropped or replaced (`vec_clear`, `vec_pop`, `vec_set`,
`vec_truncate`, …), and when that element's own buffer moves. It does not
end when `xs` grows: a `String`'s buffer stays where it is when the Vec
holding it moves. The same holds:
- for a loop over a field: replacing `. r xs` ends the view, replacing
  `. r name` does not;
- for a loop over a borrow or a cursor: what it borrows from;
- for a loop over a part of a call's result (`~ x . ( vec_at [B] bs 0 )
  items`, a `box_get`, `rc_get`, `map_get` or `vec_get` payload, a
  function of your own that lends): what the call lends from;
- for an inner loop over an outer loop's element: what the outer loop
  iterates;
- for a function of your own that hands such a view of its parameter's
  element back, in a container, a struct, an option or an enum, or as a
  bare `s`: directly, through a binding, or handed on from another such
  function. Its callers depend on that argument's elements, also when the
  function comes later in the program.

The loop's element is gone with its loop: a later binding of its name, or
a later loop of the same name over another container, is another value
and ends none of these views. A closure that captured the element holds a
copy of its handle: it is tied to the container's elements, as a closure
over a `vec_at` binding is (§2.11).

A change made through `x` is made to an element of `xs`: growing,
clearing or replacing it ends the views of the elements' contents taken
before it, as the same change through a `vec_at` binding does. The mark is
one level deep: growing an element of `xs` ends a view of a String inside
that element, as the `vec_at` spelling does.

```nurl expect-error="'ws' holds a view of an element of 't'"
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ ( Vec s ) ws ( vec_new [s] )
{
    : ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `a heap string` ) )
    ~ x t { ( vec_push [s] ws ( string_data x ) ) }
}
( nurl_println ( vec_at [s] ws 0 ) ) // error: 'ws' holds a view of an element
                                     //        of 't', which went out of scope at
                                     //        the end of its block
```

```nurl
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ ( Vec String ) t ( vec_new [String] )
( vec_push [String] t ( string_from `a heap string` ) )
: ~ ( Vec s ) ws ( vec_new [s] )
~ x t { ( vec_push [s] ws ( string_data x ) ) }
( vec_push [String] t ( string_from `grown: its strings stay where they are` ) )
( nurl_println ( vec_at [s] ws 0 ) )   // fine: t lives, and growing it moves no string
```

A string binding (`s`) is a view or an owner. One that owns its buffer —
bound to an allocating call, or a mutable one born from a literal or an
owned string — is an owner like a `String`: a copy of it (`: s y x`, or an
argument a callee may hand back as is) is a view of its buffer, and ends
when the binding is given a new value (which frees the buffer) or ends.
Handed back by name, the binding's buffer goes to the caller. A value
assigned to an owning binding is copied unless it is fresh, so the binding
never borrows what it is given.

### 2.11 Closures hold their captures

A closure holds every value it captured for as long as it can run. A
closure cannot give a capture, or its own `inout` parameter, a value that
may hold a view (`= w @ V { ( string_data b ) }`, a field store, a push
that keeps it): a closure's type does not say what running it stores, so
nothing where it runs would follow the view. A function's `inout`
parameter does that, and every call follows it (§2.10). Invoking a closure
reads all of its captures, so releasing a capture through its original
name and then invoking the closure is a use after move:

```nurl expect-error="'f' holds a view of 'v'" expect-error="it was handed to 'vec_free', which takes it over"
$ `stdlib/core/vec.nu`

: ( Vec i ) v ( vec_new [i] )
: ( @ i ) f \ → i { ^ ( vec_len [i] v ) }
( vec_free [i] v )
( nurl_println_int ( f ) )     // error: 'f' holds a view of 'v' …, and 'v'
                               //        ended at line N — it was handed to
                               //        'vec_free', which takes it over
```

This holds for a direct call, for a call through a function that invokes
its closure parameter, for a closure captured by another closure, and for
a mutation inside the body as much as a read. Running a closure is also
what its body does to its captures: one that changes, reallocates or
drops elements of a capture ends the views and borrows of that capture at
the call — made directly, or by a callee the closure is handed to.
Capturing an already-released value is rejected at the closure literal.

A closure that changes a capture this way is a second route to it, so
the exclusive-call rule (§2.4) covers it. Handed to a call — or called
itself — it may not meet another argument that reaches that capture:
the binding itself, a borrow or a view of it, or another closure that
captured it. Inside the callee the two would be unrelated names, and the
change through the closure would leave the other dangling (h274–h277,
h280). Hand the callee what it needs as a parameter instead — the
WebSocket deflate loop gives its handler the context it reads with
(`ws_serve_messages_deflate_with_context`). A closure that runs a
closure it captured does what that one does (h278), and a closure whose
body changes a capture may not also hold a view or a borrow of it
(h279). Inside a closure body, running a closure the caller chose — a
closure parameter, or a closure a parameter holds in a field or an
element — ends the views of every binding the closure captured by
reference: its captures are not known here, so it may re-enter this
closure and grow what it captured (h285–h287). A closure
stored into a struct, or handed to a function that keeps it, makes that
owner depend on the captures: releasing a capture while the owner may
still run the closure is an error. Loading a closure value, and dropping
the closure's own environment at the end of its scope, is not a use.

A closure holds a copy of the handle of a value it captures by value —
and so does one a call returns over an argument it captured without
taking it over (`: f ( mkc x )`, an iterator from `iter_from_vec` or
`map_iter`), or through a combinator that took such a closure over
(`( iter_map ( iter_from_vec v ) g )`). It reads through that copy when
it runs, so it ends when the value does: the binding released, given a
new value — with `=`, or by a callee that may replace the `inout`
argument or an owned field of it — or a field of it replaced. The value
growing, or its elements set, removed or cleared, does not end it; the
closure reads what the value holds then (h299–h310). Returning such a
closure past the value is rejected as returning any view is. A closure
stored into an owner — a container, a struct field — copies in what it
holds a handle of, so the owner does not depend on that — except a value
it cannot copy: one with no Clone (a `Vec` of values with a `% Drop` of
their own, an option or a result of one, a trait object), and anything a
closure it captured holds. Its copy stays the frame's handle, so the
owner depends on that value: returned, or stored into storage the caller
holds, it is rejected as a view of the value would be (h680–h688; share
the value through an `Rc` instead, whose handle is copied).

A value lent out of another — an element bound with `vec_at` or
`vec_get`, a field borrowed out of a struct, a `??` payload read in
place, a parameter's element, a `~` loop's element — is a copy of the
handle in an element of what it was lent from. A closure that captures it
by value, or one a call returns over it, holds that copy too, good exactly
as long as the element is: the closure ends when the container is
released, moved or given a new value, or when its elements are dropped or
replaced (`vec_clear`, `vec_pop`, `vec_set`, …). The container growing,
or the element's own buffer growing, does not end it. Kept past its
container, run after the elements were cleared, or handed to another
thread after that, it is refused. Stored into an owner that copies it in,
or handed to another thread, the closure takes its own copy then, so only
the one kept in the frame depends on the container.

```nurl expect-error="'f' holds a view of an element of 't'"
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ ( @ i ) f \ → i { ^ 0 }
{
    : ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `a heap string` ) )
    : String e ( vec_at [String] t 0 )
    = f \ → i { ^ ( string_len e ) }
}
( nurl_println_int ( f ) )   // error: 'f' holds a view of an element of
                             //        't', … 't' went out of scope …
```

The mechanized proof (`formal/A2`, [`RULES.md`](../formal/RULES.md))
covers this rule, with one difference on the conservative side: the
calculus admits, beside a closure that changes a binding, another closure
that changes it the same way; the compiler rejects any other route to it.

### 2.12 A stored value belongs to its owner

A value stored into an owner (an aggregate literal, a container through
`vec_push` or `map_set`, a function that keeps its parameter) belongs to
that owner. Releasing it again through the original name is an error:

```text
error: 's' is consumed here, but its value was stored into an owner at line N …
```

To hand a value on and keep one, store a copy (`string_clone`,
`vec_clone`, `mem_dup`).

A standard-library generic that keeps an argument of a bare type
parameter (`@ rc_new [A] A x`) in memory it manages by hand takes the
argument over when its type owns what it holds: `rc_new`, `rc_set`,
`rc_replace`, `arc_new`, `shared_new` keep the value in the counted block,
which releases it when the block goes. The name it was handed under is
moved there, as by a `sink` (a read after it, or of a view taken from it
before, is refused; a binding that is, or may be, a lend hands over a
copy), and the function owns it from the call on, so a panic before the
store releases it (AGORA-1096, AGORA-1094). A parameter of a concrete
type that a library function keeps by hand (a relay client, a connection
in a server's table) stays a view: the caller keeps it and closes it
itself. A program's own `unsafe` function that stores a parameter through
a pointer keeps a view of it (the caller still owns it) unless it declares
the parameter `sink`.

### 2.13 A raw string in a value is a view

A raw string (`s`) held by a struct, an option, an enum, a slice or a
container is a view: it owns nothing, and nothing releases what it points
at. Owned text in a value is a `String` (a field, a payload, a
`( Vec String )`), which releases itself wherever the value goes. So in
safe code a *fresh* string — the result of a call that hands its string
over (`nurl_str_cat`, `nurl_str_int`, `nurl_read_file`, …) — cannot be
stored there, nor handed to a parameter that keeps it (`vec_push [s]`,
`map_set`):

<!-- doctest-prelude
$ `stdlib/core/string.nu`
: Rec { s name i n }
: s a `a`
: s b `b`
-->
```nurl expect-error="owned by nothing"
: Rec r @ Rec { ( nurl_str_cat a b ) 1 }   // error: a fresh string stored
                                           // here is owned by nothing
```
<!-- doctest-prelude
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
: i k 7
: ~ ( Vec s ) names ( vec_new [s] )
-->
```nurl expect-error="handed to 'vec_push'"
( vec_push [s] names ( nurl_str_int k ) )  // error: … handed to 'vec_push',
                                           // which keeps it
```

Hold a `String` instead, or bind the string first — `: s x ( nurl_str_cat
a b )` — and store the binding: the value then holds a view of `x`, which
the walk keeps from outliving it (§2.10). A string binding that owns its
buffer is an owner like a `String`: a copy of it is a view of the buffer,
and a closure or a struct handed back holding one is checked like any
view. A parameter that takes a string over says so with `sink`, and
adopts it (`string_adopt`, §1). `unsafe` code and the standard library
manage raw strings by hand, and there a field a struct literal gave a
fresh string is the struct's to release.

A copy of a value that holds views holds the same views: they point
where the original's do, and the copy is good only while that storage
is. That covers `( mem_dup t )`, an element taken out (`vec_pop`,
`vec_remove`, the payload of `?? ( vec_pop … )`), a clone (`vec_clone`,
`vec_filter`, `Deque_clone`, `map_clone`, a clone of a clone), and what a
function of your own makes of its argument's views: hands back a copy of
them (`^ ( vec_clone [s] v )`), or copies them into another argument (a
wrapper of `vec_extend`). The caller's result, or that argument, then
depends on what the argument it was given holds. Copy the strings
themselves (a `( Vec String )` copies each element deep) for a copy that
outlives them.

A copy of a part of a value — an element of a `( Vec ( Vec s ) )`, a
field, a slice — holds what that part holds, not the storage the part
is in: `( vec_clone [s] ( vec_at [( Vec s )] vv 0 ) )` outlives `vv` as
long as the strings it views live — unless the value views its own
storage (an element viewing a sibling's String, a field viewing another
field): then a copy of a part of it holds views of it, and outlives it
no longer. An element viewing a sibling's buffer, or the payload of a
sibling's `Rc`, ends with that sibling: after `vec_remove`, `vec_pop`,
`vec_truncate` or `vec_set` on the Vec, which may take that sibling out,
a read of the Vec's elements is refused, since which element went is not
known. An element's view of its own parts goes with the element, and the
elements left keep what they view of other bindings (AGORA-1156). A view
copied whole is the same view:
`( mem_dup @ Tok { Word ( string_data line ) } )` points into `line`. A function that copies a view of its parameter's views into a
string global, or hands one to another thread, is refused as it is for
a view parameter itself (§1, §6.5): those views point into storage its
caller owns. A function the checker does not walk
for views (the standard library, a function marked `unsafe`) is taken
to leave each `inout` argument whose type holds views holding whatever
its other arguments hold, as it is taken to hand back a result that
does; a view of an argument's own storage it keeps is its author's word
(§3).

### 2.14 A destructor's drop is a use

A value whose type has a `% Drop` of the program's own runs that code when
it is dropped, and the code may read the views the value holds — directly,
or in a field, an element or a trait object's boxed value. So its drop is
a use of what those views point into, as in Rust's drop check. A source of
its views that ends first is refused where it ends: reallocated or moved
while the holder lives, ended with an inner block the holder outlives, or
dropped before the holder because it was bound after it (§1: newest first):

<!-- doctest-prelude
$ `stdlib/core/string.nu`
: W { s v }
% Drop W { @ drop W self → v { ( nurl_println . self v ) } }
-->
```nurl expect-error="'w' still holds a view of it"
: ~ String s ( string_from `a heap string` )
: W w @ W { ( string_data s ) }
( string_push_str s `, grown` ) // error: 's' ends here — … — while 'w'
                                //        still holds a view of it; 'w' is
                                //        dropped later, and its destructor
                                //        may read that view
```

A holder moved on some paths only — handed to a `sink` in one branch of a
`?` or one arm of a `??` — is still dropped on the others, so it counts as
one that lives: only a holder moved on every path is gone before its
source ends. And such a holder gains views only of bindings declared
before it: given a view of a younger one — by an assignment, or pushed
into a container of them — it is refused where it gains the view, even
if it is pointed back before the younger one ends, because a panic in
between unwinds them newest first too.

Bind the holder after its source in the same scope, end it first in a
block of its own, or have it hold a copy that owns its data. A value with
no destructor of its own — a struct of views, a `Slice` — reads nothing
when it is dropped and is not affected. A value lent by a call
(`arc_get`, a field accessor) is dropped by its owner, not here.

What the destructor changes, it changes where the value is released, as
a call of it would. A destructor that clears or grows the payload of an
`Rc` the value holds a share of ends the views that another handle on the
same `Rc` took (§2.10), at each of these places where the value is
released without a call written there: the end of its block or of a loop's round, a `break`,
the old value of `=` or of a field it was in, a temporary that its
statement or the call it was lent to is done with, and a `sink` parameter
its callee lets go, which the callee's summary carries to the caller. A
container, a `Box`, an option or an enum holding such a value runs its
destructor when released. A destructor that only reads the payload ends
nothing. Read the view before the release, or take it again after.
A function's exit counts too: a return that hands back a view read through
the payload such a destructor changes is refused. So does a closure: one a
call hands back holds what its maker took over (a `sink` argument it
captured), and releasing it runs those values' destructors.

## 3. Outside the rules

The rules cover all safe code. What they do not check is a stated
boundary:

- **The body of an `unsafe` function.** Raw pointers, pointer casts, the
  raw-memory primitives and foreign calls are allowed only there, and the
  function's author vouches for it (spec §3.3d).
- **Positive thread-safety assertions.** `% Send T { }` and `% Sync T { }`
  stop the derivation at `T`: nothing inside is examined, what a
  `Sync` type holds is not frozen through it, and a change made through
  a `Sync` value borrowed by value is taken to be synchronised by it
  (§6.5). So `% Sync T` says: every change reachable through a by-value
  copy of a `T` is synchronised by `T` itself. A copy of a struct is a
  copy of its handles — a copied `Vec` or `String` handle reaches the
  one buffer — so the mark on a struct with a plain `Vec` field vouches
  for that `Vec` too. Asserted wrongly,
  they let two threads race an `Rc`'s count or a `Cell`'s bytes, so
  outside the standard library they are written `unsafe % Send T { }` /
  `unsafe % Sync T { }` — an unchecked promise, spelled like an unchecked
  body — and `nurlc --unsafe-report` lists them. Every other marker is
  checked code and needs no `unsafe`: `% NotSend`, `% NotSync` and
  `% Frozen` only add checks (a value that may not cross, may not be
  shared, or lends only read-only views), and `% Resource` only changes
  when a cycle is collected (§7.7). A safe module may write
  `% Frozen T { }` on a type with a `Cell` inside: the compiler then
  rejects more, never less — what a frozen `T` lends is read-only, and
  the `Cell` still does not make `T` `Sync`, so it cannot reach two
  threads through an `Arc` or a read guard either (`h317`).
- **Foreign-function claims.** A foreign (`&`) declaration's `in`, `sync`
  and `nocapture` (spec §7.2) say what the C code does with a pointer —
  only reads it, changes it only atomically or under its own lock, keeps
  nothing of it in its result — and every call's checks take them at
  their word: a frozen view may be handed to `in` or `sync`, a temporary
  is released after an `in` call. A foreign function is called only from
  an `unsafe` function outside the standard library, and its claims are
  listed by `--unsafe-report` beside it.
- **Logical leaks.** A cache or map that a program keeps growing and never
  shrinks holds memory that is still reachable. That is program
  behaviour, not a leak the memory model can see.

A panic is not outside the model: what a panic abandons is reclaimed
(§7.2).

## 4. Practical guidance

- **Read the diagnostic as a rule and a fix.** It names what moved or
  ended where, and the change that satisfies the rule: clone the value,
  keep the owner in an outer scope, send it through a channel, declare
  the parameter `sink`.
- **Copy to keep.** Handing an owned value to a consumer and keeping it is
  not possible; that is the move. Take a copy (`string_clone`,
  `vec_clone`, `mem_dup`) or restructure so the consumer borrows.
- **Use the safe element access.** `vec_at`, `vec_put` and `vec_get` are
  bounds-checked and compile to the same loop as raw pointer access when
  the loop only reads. A loop that writes one `Vec` while reading others
  (a kernel: `c[k] = a[k] + b[k]`) indexes `Slice`s of them instead
  (`slice_from_vec`, `slice_at`, `slice_put`): a slice keeps its data
  pointer and length in registers, so the bounds checks leave the loop
  and it vectorises exactly as raw pointer code does, where `vec_at` /
  `vec_put` re-read both from each Vec's control block past every store.
  A `~ <` loop whose indices are its counter plus an offset fixed for the
  loop (`( vec_put px + row x c )`) needs neither: nurlc runs it as a copy
  without the checks when, at its entry, every index it can form is
  inside its Vec, and as written otherwise (AGORA-1182). The copy rests
  on the lengths the guard read at entry: in a loop that also shrinks one
  of its Vecs (`vec_truncate`, `vec_pop`) the access keeps its check
  against the current length, so an index past the new end still panics.
  A matrix row, or any run a loop walks to its length, is a
  `slice_window` (`slice_prefix` from 0): it is checked once, and the
  loop over it needs no check per element. Several windows of one `Vec`
  may be read and written together when its elements own nothing.
  `vec_data` + `unsafe` is not faster than either — `mlp`'s training loop,
  rewritten over windows, runs 26% faster than its raw-pointer form.
  A buffer a library owns is lent the same way: `gpu_host_f32` views a
  GPU staging buffer as a `Slice f32` that lives no longer than it, and
  yoloe's mask and image-packing loops over windows of it run 10–30%
  faster than the `nurl_peek_f32` / `nurl_poke_f32` loops they replace.
  A file is lent the same way: `file_map` (stdlib/std/mmap.nu) maps it
  and `mapped_bytes` views it as a `Slice u` held to the `MappedFile`;
  binary formats read and write little-endian words in a byte view with
  `slice_u16_le` / `slice_u32_le` / `slice_u64_le` and their
  `slice_put_*` twins — one check per word, the bytes fused into one
  load by LLVM. safetensor's dequantiser reads that way, 6–24% faster
  than the pointer loops it replaces; a view that has to outlive its
  storage becomes a Vec of its own with `slice_to_vec`.
- **Put a contract where it is kept.** A function that only its caller
  can make sound (an address it is handed, a size it trusts, kernel code
  it runs) is `raw @` (spec §3.3e): the caller that allocated, checked or
  wrote it is the `unsafe` one, and the code above that stays safe.
- **Share mutable state through a handle.** Between threads, send it
  through a `Channel` or keep it in a `Locked` (§6.5); an `Arc` shares a
  value nobody changes. Independent work over an index range is
  `par_map_index n threads f` (stdlib/std/par.nu): the results come back
  by index, with no result slot handed to a thread by its address. Within a thread, to share a closure beyond the
  data it mutates, move that data into a heap-backed handle and capture
  the handle by value.
- **Graphs.** A graph that is built once can be an `Rc` / `Arc` structure.
  A large graph that is rewired constantly is simpler and cheaper as a
  `Vec` of nodes addressed by index (§7.7).

## 5. Summary of checks

| Fault | Where it is caught |
|---|---|
| Use after move, maybe-moved read | §2.1 |
| Double release (two owners of one buffer) | §2.1, §2.2, §2.12 |
| `nurl_free` of a compiler-dropped value | §2.1b |
| Stack reference escaping its frame | §2.3, §2.7, §2.8 |
| Aliased `inout` argument | §2.4 |
| Mutating a container while iterating it | §2.5 |
| Consuming an outer binding in a loop | §2.6 |
| Stale view after reallocation, wherever the view was put | §2.10 |
| A destructor reading a view whose source ended first | §2.14 |
| A container changed by a call while a view of it is another argument | §2.4 |
| A closure run that changes a capture with live views | §2.11 |
| A closure that changes a capture, beside another route to it in one call | §2.11 |
| A closure that gives a capture, or its own `inout` parameter, a view | §2.11 |
| A closure read out of an owner, called after the owner changed | §7.5 |
| A borrowed part of a temporary that cannot be copied | §6.2 |
| A view of a temporary kept past the call that uses it | §1 |
| Releasing a value a closure still holds | §2.11 |
| Borrow used after its owner moved, ended, or was reassigned | §6.2 |
| Non-shareable value crossing a thread boundary | §6.5 |
| Changing an `Arc`'s payload, which clones read without a lock | §6.5 |
| Cycle of thread-shared handles | §7.7 |
| Out-of-bounds element access | bounds-checked (`vec_at`, `slice_at` and a slice's `. s k` / `= . s k v` panic, `vec_get` returns None) |
| Raw pointers, casts, raw memory, foreign calls | only inside `unsafe` (spec §3.3d) |
| A raw pointer handed out by a call, a caller-given length, a C `FILE*` | only inside `unsafe` (§6.2) |
| A null string read as text | reads as the empty string |
| An allocation size that cannot be represented | panics before allocating |

Integer division and remainder by zero panic with a message; they are not
undefined behaviour.

## 6. The guarantee

### 6.1 Two layers

Memory safety rests on two mechanisms:

1. **Auto-drop (§1, §7) makes the base safe.** Every value has one owner
   at a time, tracked by a drop flag that a move clears (§7.6), and a
   borrowed value stored into an owner is copied. The compiler therefore
   never releases a value twice of its own accord.
2. **The ownership rules (§2, §6.2) reject the programs** in which the
   programmer's code would: a value read after it moved, a borrow used
   after its source ended, a reference that outlives its frame, state
   shared between threads without synchronisation.

### 6.2 The guarantee

**Every program the compiler accepts, outside the bodies of `unsafe`
functions, is memory-safe and leak-free:** no use after free, no double
free, no read through a dangling view, no out-of-bounds access, no data
race, and nothing it allocated is left unreleased, on the panic path as
much as the normal one (§7.2). Rc cycles are collected (§7.7).

0.71.0 named one exception: a `Slice` built from a `Vec` was not tracked
as a view of it (hole probe `tools/fuzz/holes/h32`). It is closed: views
are now values (§2.10), tracked through every place one can be put.

**The holes known open are listed in [`LIMITATIONS.md`](LIMITATIONS.md)**,
one entry each with its shape and how to stay clear of it until its fix
ships (one file each in [`tools/fuzz/holes/open/`](../tools/fuzz/holes/open/),
so two PRs never edit the same list). Agora #247
(a closure consuming one capture released another) and #252 (a holder
moved on only one branch) are closed in 0.83.0. Agora #224 is closed in 0.83.0: a destructor (`% Drop`) runs at its value's scope end and may
read a view the value holds, and when what the view reads ended first
(reallocated, moved to a `sink`, or released at a scope end, which ran
drops in declaration order) it read freed memory. Scope-end drops now run
newest first (§1), and such a drop is a use of what the view points into
(§2.14).

Every other hole found is closed (0.81.0 to 0.83.0; old ids h426–h974,
named probes since then). Most were one shape in many contexts: a value lent out of one
of the function's own locals, by a call, a try, a join's arm, a value
block's tail or a binding of any of them, was handed back, stored,
assigned to an `inout` parameter or given to a `sink` as if it were the
function's own, and the local released it on the way out. Such a value is
copied now where it lent. A value that cannot be copied (a `% Drop` type,
an option or a result of one) is refused, and a lend of a parameter stays
a lend. A binding that holds part of a local (`: String s ( gets w )`) is
a cursor over that part, never the local's whole value. Beside those:
a `;` defer that releases what a return or a block hands back is
refused, a `Fiber` is a move-only handle that `fiber_join` takes, the
standard library's raw entry points are safe for every argument, a
literal field of another shape is refused, and a raw string an early
return left in a loop's slot is freed. Before them, *a field of a
call's lent result handed to a `sink`* — `( string_free . ( box_get b )
name )` — went over as is, and the owner released it again (agora #150,
h424–h425): the callee is handed a copy now, as a bare lent result is
(h228), unless the field left with the read. *An option of a
String kept by a callee* — `( vec_push [?String] out o )`, directly or
through a helper — was not tied to the container's life the way a String
or a struct is ("stored in 'out'"): the row that ties them was written
only for handle types (agora #149, h421–h423). *A `~` loop's
container released in its body* — given a new value (`= xs …`, `= . r
xs …`), handed to a callee that takes it, or reassigned by a closure the
body runs — released what the loop was reading (agora #147, h416–h420):
the foreach rule asked only for container mutators and `inout`
arguments, and now asks for those too (§2.5). And an `inout` callee that
hands a field of its parameter to a callee that takes it empties the
caller's field; its replacement summary now says so, so a borrow of the
field the caller holds ends at the call (§2.4). *An option
parameter's payload handed back* — as the value of a `??` (`^ ?? o { T s
→ s F → … }`), through a local over the parameter, in a generic — left
the caller's option holding what the function gave away (agora #146,
h408–h415): the parameter was only kept. A parameter whose value a
function moves on through a cursor over it is an inferred `sink` now,
as a parameter whose field it takes is. (Since AGORA-995, D4c, a
payload handed back as the value of a `??`, or by a `:` binding of one,
is lent instead, per call, as `^ x` inside the arm always was: the
caller keeps its option, and releasing the result is refused.) *A field handed to a
callee that takes it* was taken from bindings that could not give it
(agora #145, h389–h404). A function that hands a field of its by-value
parameter to a consumer owns the parameter and drops the rest of it, but
its caller's binding was not moved, and the caller read the struct after
the call: such a parameter is an inferred `sink` now (§1, Inferred `sink`). A `vec_at`
copy, a binding read out of another's field and a closure's capture have
the field emptied only in their own copy, while the owner releases it
again: handing such a field to a callee that takes it is rejected (§7.6).
And a closure or a view over a struct outlived a field of it handed to a
`sink` — the borrow sweep took the hand-over for a change of elements,
which a view of the binding outlives; it ends them as a field replaced
does. *A field a closure gives a new value through its by-reference
capture* leaked the value it held (agora #144, h405–h407): it is released
under the binding's drop flag, which the env carries, and a binding that
borrows its value cannot be given one there — the value stored would have
no owner — so that assignment is rejected (§2.11).

**Closed before it:** *a closure a
function returns over a parameter* it captured without taking it over is
a view of the caller's argument (h299), and the function's summary of it
(`retclo`) recorded only a closure literal written in the `^` over the
parameter by name. Bound to a local first, joined, given a new value, or
over a local view of the parameter (`: s v ( string_data s ) ^ \ → v {
… v … }`), it was the caller's to release the argument under — and the
closure read freed memory. What a returned value that may hold a closure
lends is now read off its source expression, through the closures, views
and borrows of the frame it names (agora #141, h384–h388). *A `UdpSocket`*
was the runtime record's address with no drop: read after `udp_close` it
read freed memory, and a socket never closed leaked its record and fd. It
is a handle with a drop now, as every other resource is; `udp_close` only
stops the socket early, and its last owner releases it (agora #139,
h382–h383). Handing one to a fiber as its only owner needed a way to move
a payload out of an option binding: a closure handed to a thread or
fiber that captures a match's payload, or a binding read out of one,
moves the option's owner with it, so the crossing check (§6.5) sees one
owner (agora #140). *A view of a call's temporary argument kept past the
statement* — `: s v ( first ( string_from … ) )`, a closure over the
temporary, a return or an assignment of the view, a callee that keeps
it — left the temporary owned by nothing: it leaked. Such a view is
rejected now (§1, Temporaries; agora #138, h378–h381).

**Closed before them:** *an `inout` argument whose
binding does not own its value*, is closed (agora #135, h367–h370): a
cursor over another binding, a field read or a value `arc_get` lends,
handed to a callee that gives that parameter (or a field of it) a new
value, released what the owner still held. The rule had covered only a
`: ~` copy of a parameter (h295); the walk now refuses any argument in a
borrow state on any path (§2.4).

The one before it, *a share made before a library handle moves to a
thread*, is closed (agora #121, h349–h358). A library
handle over a counted block (§7.6) is copied by sharing, and its copies
are one state. A copy made *before* the handle moved — `( PNCounter_share
a )`, a literal that stores `. h c`, a `Vec` or a closure holding one, a
copy taken out of a `Locked` — is another owner no checker can follow to
the move, since any store of a borrowed handle makes one. So the
crossing checks at run time: a value going to another thread carries
every owner of such a handle it reaches, or the crossing panics (§6.5).

**Every other hole is closed.** The 0.72.0 and 0.73.0 release reviews found safe programs
the compiler accepted and that leaked, freed memory they did not own or read
freed memory; converting the packages' handles to `Arc`, removing
gratuitous `unsafe` across `packages/`, modelling closures for the
mechanized proof and making closure types generic arguments found more;
all are closed, each a probe CI now holds:

- an owner moved by one argument of a call and read by another (§2.1),
  and a keyword-argument call to a forward function that consumes its
  argument;
- a raw string handed to `string_adopt` or a `sink s` parameter: only a
  declared `sink` takes a raw string over, its callee releases it, and a
  caller hands over its own string or a copy (§1);
- a view that left through a helper's return value (`^ ( pick x )`, a
  closure or a `Vec` the helper built): a returned call result is the
  caller's own string, or a copy, and a call's result holds views of what
  the callee lends, stores or hands back inside it;
- a view stored into storage the caller holds — a `Vec` parameter, an
  alias of one, a field of an `inout` struct — or into a field of a
  struct that outlives the binding viewed: rejected;
- `mem_forget`, `mem_take`, `mem_put_back` and the `rcbox` primitives in
  safe code: `unsafe` only, as spec §3.3d says;
- a destructor that panicked (it ran twice), reassigned a field of its
  receiver (the old value leaked) or handed its receiver to a disposer
  (its fields leaked), and a closure defined inside a `% Drop` impl (it
  ran the impl's epilogue): see §7.6;
- a closure value called with a fresh string (the string leaked);
- a source whose path merely contains `/stdlib/`, which was compiled as
  the trusted standard library: only a file inside the real standard
  library tree (where `stdlib/` imports resolve) is trusted.
- a standard-library function with no raw memory in it, which was
  trusted with the rest of its file: one that handed back a view of a
  value it released compiled clean and its caller read freed memory.
  Only a library function that uses raw memory is trusted now; one that
  does not is checked as a program's function is, and
  `tools/stdlib_eager.sh` compiles every library function in CI
  (AGORA-1114).
- a package's own `stdlib/` directory, built from the package's root.
  `stdlib/` imports resolved there first, replacing library functions
  for the package and its dependencies, and with a `core/vec.nu` in it
  the directory was trusted as the library. Now `stdlib/` imports resolve
  in the selected library only (`$NURL_STDLIB`, else the working
  directory), and only that tree is trusted (AGORA-1050).
- a zero value of a type that has none: a struct literal that left out a
  `Vec`, a library handle or a closure field, an enum literal that left
  out such a payload, an option or result literal that gave only its tag,
  a bare variant whose payload is one, `vec_zeroed` / `rc_zero` / … of
  one, or a number where one was expected (`: ( Vec i ) v 0`, a `0`
  argument). Each made a value with no control block, shared block or
  code, and the first use read or called through null; outside `unsafe`
  none of them is accepted (spec §4.1);
- a `;` defer that used a field a returned literal had moved out of its
  struct (`^ @ ?V { T . x f }`): under a defer the literal takes a copy and
  the struct keeps its own;
- a drop hook with nothing of its own to do (`@ H_drop sink H h → v {}`,
  the hook a handle over an `Arc` needs) dropped its receiver at the end
  of the hook, through the drop glue that calls the hook: unbounded
  recursion, a stack overflow at `-O0` and a hang at `-O2`. A drop hook is
  its receiver's destructor; the fields go afterwards by drop glue;
- a field taken out of a struct *cursor* — a binding copied from another
  (`: E b a`, `: E m m0` over a `??` payload), which still drops its own
  slot — by a returned literal, a binding read from it, or a `sink`
  argument: the owner freed what the taker now held. The take empties the
  field in each owner the cursor is over (a parameter owner is consumed
  with it), and a literal copies a field nobody gave up while the struct
  still holds that very handle;
- a returned literal that took a closure field of a struct this function
  owns skipped the struct's drop, leaking every other field it held: the
  closure moves out as a handle field does;
- a `?` join whose arm is a call answering ownership per call, copied
  because the last identifier inside the call was an owned string: the
  result the call handed over was never released. It is freed right after
  the copy.

Making module state and raw-pointer records manage themselves (field
stores through a pointer that replace, module globals that own) found
nine more, closed the same way (h195–h203):

- a closure stored into a struct field or a slice kept only a view of a
  `String` its maker's frame owned, and read it after the frame ended:
  the stored environment now owns its captures (§7.5);
- a binding read out of a field (`: String b . s name`) read freed memory
  once the field was assigned, here or through an `inout` parameter: the
  replaced value is handed to that binding instead of dropped;
- an option or a result field, and a whole `inout` option, assigned over
  without dropping what it held (§1);
- a local option moved into an `inout` place, and a borrowed parameter
  assigned over one, each leaving two owners of one value (§1);
- a raw-string global assigned the result of a call that answers
  ownership per call — or a `?` join of one — recorded the fresh string
  as not its own, and each reassignment leaked the one before: the global
  takes over the owner the call's guard slot proves (§1);
- a mutable string binding declared from a `?` join of views or literals
  (`: ~ s r ? c a b`) and then advanced like a cursor (`= r ( rest_of
  r )`) had no owner slot, so no fresh string assigned to it was ever
  released: it gets the empty one a cursor declared from an identifier
  or a call already had.

Making the TCP handles close themselves found four more (h204, h205,
h207, h208), and probing h205's rule a fifth (h206):

- a closure a fiber or a thread runs, capturing a `??` arm's payload (or
  a parameter its caller frees), only viewed it, and the fiber read what
  the arm's end had released: every spawn runs on a copy of the
  environment that owns what the environment only viewed
  (`nurl_closure_own_copy`, §7.4);
- an aggregate literal moving a binding into one field while another
  field handed the same binding to a callee that consumes or keeps it
  (`^ @ Two { t ( wrap t ) }`) made two owners of one value: a literal's
  fields are checked against each other as a call's arguments are, a
  callee whose summary is not final being decided at module end;
- a literal nested in another's field (`^ @ Two { t @ Holder { t } }`)
  moved the binding a second time unseen: a nested literal hands the
  names it moved in bare up to the literal around it, which checks them
  as moves of that field;
- a parameter handed to a callee that keeps it — and releases it, or
  keeps it in a result the caller then releases — was still readable
  after the call, though the call had cleared its drop flag: a parameter
  moves into a callee that keeps it, as a local does, unless the callee
  puts it in its container argument (an escape: `vec_push`, §7.6).

Rebuilding the standard library's own owners on self-releasing parts
found a sixth (h209): a struct holding a value with a `% Drop` of the
program's own inside a container — `: Imp { ( Vec R ) xs }`, or a Box,
an option, an enum payload — was never dropped. It could not be copied,
so it was no handle, and the compiler wrote a field-by-field drop only
for a struct whose own fields had the `% Drop`. Such a struct now gets
that drop wherever the value sits inside it (`__holds_user_drop`).
Rebuilding `BTree` found a seventh (h210), in the library rather than
the compiler: `btree_remove` took a value out of an inner node before
merging the kids around it, and the merge moved the emptied slot down.
A take from a place empties the place, so a value must leave its slot
only on the path that refills it.
An eighth (h211) was in the runtime: a share that read an owner count
of 1 stored 2 instead of taking the locked add, on the premise that only
the one owner could be sharing. A clone is asked of a borrow, and every
thread holding an `Arc` borrows the handle in its payload at once, so the
threads' shares were lost and the value freed under the payload. A share
now always takes the locked add; only a release keeps the shortcut.
Following an `Arc`'s payload through the borrow walk (§6.5) found two
more in the walk itself. A binding bound to a call whose lent argument
was itself a lending call — `( vec_at ( vec_at top 0 ) 0 )`, `( vec_get
( arc_get a ) 0 )`, a `??` over one — borrowed only what the outer call
was handed directly, which was a temporary, so it borrowed nothing and
outlived `top` (h214). Such a binding, and a match's payloads, now
borrow what the inner calls lend: the row carries the call's source
expression. And a helper that handed back an element its accessor lent
(`^ ( vec_at xs 0 )`) said it lent nothing, because the accessor — a
generic, instantiated at the end of the module — had no summary yet when
the helper's was written: a caller's temporary was dropped under the
result, and a caller could release `xs` while still reading it (h215).
The positions handed to such a callee are noted, and which parameters
the helper lends is settled on the final summaries. A third was a value
handed out of a block through a binding the block declared — `: v { : t
( vec_at outer 0 ) t }` — which borrowed nothing: the walk resolves names
where the value is used, and the block's own had ended (h216). A
value-position block now notes what each binding it declares holds, and
its value names that instead.
Probing the one source the walk still left unmodelled — the result of
a call through a closure value — found that a body's *final value*, the
one it falls off with when no `^` is written, was not judged as `^`
judges it. A closure falling off with what it only lent — `( vec_at
outer 0 )`, a capture by name, a field of one, a binding that owns
nothing — handed that to a caller that takes a closure's result as its
own, and the caller released `outer`'s element (h217). A function
falling off with a lend — `@ idv ( Vec i ) v → ( Vec i ) { v }`, `{ (
vec_at xs 0 ) }`, `{ . b items }` — was summarised as handing over a
value of its own, and every caller released its argument's contents
(h218). Written with `^`, both were sound. Now a function body whose
final statement is a name, a call, a field read or a literal compiles
it as the `^` it means (the statement's end is read off the source text, so
nothing is lexed twice), and a closure's final value is copied unless
the body owns it — the callee's answer for a call, the drop flag for a
binding it keeps, and always for a field read except out of a call that
handed the whole over. `tools/metamorph/spellings.py` holds the
spellings side by side (`returned-lend`). Following that through found
three more. A closure handing back a value that cannot be copied (a `%
Drop` value with no clone) that it does not own — its parameter, its
capture, a field of either, what a lending call lent — released it twice
(h219): rejected. A raw string a closure lent, and any other view it
handed back, was not followed at the call (h220): the string now comes
back a copy, a view of an argument is followed as a function's is, and a
view of what the closure captured — which its caller cannot see — is
rejected. And a function handing back a field it cannot copy out of a
struct it drops returned it released (h221): rejected.

What a closure holds follows the same rules. A body that moves a value it
cannot copy out of its capture — into a literal, a container, a callee
that keeps it — takes that capture over: the enclosing binding no longer
drops it, and a second use of the closure is a use after the move
(h222). A closure that only reads such a capture holds a copy of its
bits while the binding owns what they point at, so it is a view of the
binding (its source expression `\(r)`) and the walk ends it with the
binding — handed out of the frame, it is rejected (h224). A closure that
stays in its frame and may move such a capture out carries the binding's
drop flag: the body clears it where it moves the value, and the frame
drops what was not taken — a closure never run leaks nothing (h236). One
handed back right where it is made owns such a capture in its env under a
flag of its own: the env's drop releases what the body did not take, and
running it again after the move stops with a panic (h239). So does any
closure that may leave its frame — handed to a thread, a fiber or a
callee, or bound to a name the function uses other than as a callee: the
binding is moved when the closure is made (h240–h243). A copy of such an
env takes its captures over — the env it was copied from, reached
through its own address, gives them up — so the copy a thread runs owns
them, and the original, run after that, stops with a panic (h244). And a `sink`
parameter is a binding of the function's own frame: a view of it handed
back is rejected as a view of a local is (h225).

An option or result of a value that cannot be copied (`?Res`, `! Res E`)
is registered like an option of a String: its binding drops the payload
(h223) — and a result's error that cannot be copied (h237), and an option
of an option, whose inner option is the payload (h238), and a match arm's payload is a cursor over the binding — or over
the parameter, whose caller keeps it (h226). A field scrutinee lends its
payload to the arm, and a lent payload that cannot be copied cannot be
handed to an owner (h227).

What a call only lends (`vec_at`, an accessor) is not a `sink`'s to
release: one that can be copied is handed over as a copy (h228). One that
cannot be copied cannot be stored where it is kept or released — a
callee's keeping or `sink` parameter, a literal's field — decided on the
lending call's final summary at module end (h230); nor can such a field
leave a struct that still drops it (h229).

An enum lends its payload to a match's arms (h231): read in place, handed
to a `sink` as a copy, never released by the arm. The payload ends with
the enum it is read out of: when the binding is given a new value, and
when it is handed over whole — to a `sink` callee, or one whose summary
says it takes the argument — which drops it on its way out (Agora #641;
an integer payload is no part of the enum's storage and stays readable).
An enum a call handed
over and nothing binds is given an owner for the rest of the scope
(h233), and any other temporary — discarded, or read for a field that
owns nothing — is dropped where it is left, when the call handed it over
(h232). One handed straight to another call is dropped after that call,
or becomes the result when the callee hands it back (h234). `mem_dup` —
and so every generic that copies its `T`, `box_clone` among them — is
rejected for a value that cannot be copied (h235).

Taking the packages' `unsafe` apart found four more. Every copy of an
`Rc` is the same value, and a view of it (`rc_get`) ended only when the
handle it came from was handed to `rc_set` — not another handle on the
same value: a clone (h245), a field holding one (h247), or a parameter
the caller filled with the same value (h246). The walk now ends the
borrows of every `( Rc T )` handle a function holds, of that type, when
any of them is handed to a call that may drop or replace what it holds.
Which values may be the same Rc value is read from the Rc types each
one reaches (Agora #712): a struct holding a share, a Vec of shares, a
payload whose elements are shares, an Rc two structs down or held in the
payload of another Rc are handles on every Rc of those types. What a
call may change through an argument is everything the argument reaches
(and a callee that grows an element of it counts, as one that moves its
buffer does); a view of a value is a view of an Rc's payload only where
the value is, or holds in its own storage, that Rc — so a loop over a
Vec of shares that clears each payload goes on, and growing the Vec of
shares itself ends no view of a payload. Clearing it, or replacing one of
its elements, through the library's own functions is a handle going,
which a view through another handle — a count of its own — outlives,
unless dropping an element runs a `% Drop` of the program's. The answer
is by type: two
structs that each made their own Rc look like one value to it; take the
view again after the call.
What a call may change through an argument includes what the callee
changes through a local it put that argument into: a Vec it pushed the
parameter onto, a struct field it stored it in, a literal made of it. The
callee's own summary says so however the put is spelled (Agora #793).

- The put may be a helper's. `( addto h xs )` may keep `h`, a share of it
  (`( rc_clone h )`) or a literal of it into another argument, or a field
  of an `inout` struct.
- The local may be a view of another: `x0` of `( vec_at xss 0 )`, or a
  `~` loop's element. A put into it is a put into `xss`.
- The container may be reached through a call: `. ( box_get bx ) hs` is
  `bx`'s.
- The value may be a `??` payload: `T h` of an option parameter `oh` is
  part of `oh`.

A helper that keeps a share of its parameter in a container its caller
holds tells the caller so, and the caller ends the views through any
handle on that Rc value when the payload is then replaced.

And `vec_put_back` took on trust that `x` came out of slot `i`: written
back into another slot, two slots held one value (h248). It is raw, for
`unsafe` code, as `mem_put_back` is.

And three were in the standard library's surface rather than the
checker: functions that take a runtime handle — the address of the
runtime's record for a socket — as a plain integer were callable from
safe code, so a made-up number was read as one (`tcp_conn_view`, h249), or
freed (`nurl_tcp_close`, a preamble builtin, h250; `nurl_udp_close`, a
foreign function the library declares, h251). They are raw now: the
library declares such a foreign function `unsafe & …` and marks such a
builtin raw, and a program reaches sockets through `TcpConn` (with
`tcp_starttls` and `tls_accept_conn` for a TLS upgrade).

The library's raw symbol table was the same: `nurl_sym_*`
(stdlib/core/symtab.nu) took the table's address as a plain integer (h252),
and the owning `SymTab` around it could be built from a made-up number
(h253) or shared between threads in an `Arc` (h254). The raw table is
`unsafe` only; `SymTab` is sealed (only `symtab_new` makes one), moves
rather than copies, and is `% NotSync`.

The unikernel HAL was another of the kind: `mmio_write32` and the
`virtio_*` / `virtq_*` helpers take a physical address as an `i`, so safe
code wrote to a made-up address (h255). They are raw now; a driver's
functions that reach a device register are `unsafe`. And the file layer:
`file_from_raw` took any string as a C stream and closed it with its
`File`, and `file_raw` handed a `File`'s `FILE*` out as text (h256). Both
are raw; `file_is_open` answers what a caller used the stream for.

Packages had the same shape where the language could not say it: a
function whose soundness rests on its caller — gpukit's `gk_run` and
`gk_run_dev` compile and launch kernel source over device addresses
passed as integers, `gk_buf_wrap` takes any integer as device memory —
could only be marked `unsafe`, which promises safety to every caller, so
safe code reached them with a made-up address or a kernel of its own.
Grammar v2.9's `raw` (spec §3.3e) puts that promise on the caller: these
are `raw @`, `GkBuf` / `GkMemImpl` / onnx's `RTensor` are `raw :` structs,
and the operations above them check what the kernels index (sizes
through overflow-checked products, a view inside its buffer, an
expression a kernel splices in limited to `x`, numbers and math
functions) before they launch. onnx's tensors also carry the engine and
run they came from: a tensor of an earlier run, whose device memory
rt_reset released, is refused rather than read.

Taking `unsafe` out of the rest of the packages found seventeen more
(h257–h273), closed the same way: a binding read out of a field and
stored back moves when it owns the value (h257); a file's bytes are lent
as a checked view held to its `MappedFile` (h258), and a `ZipArchive`
owns or shares the bytes it reads (h260); a join nothing takes owns
nothing (h259); a temporary argument is dropped after the call whether
the result is an option, a result with an enum error, or a value that
cannot be copied (h261, h265), and a field read out of a call's result
leaves the rest of it to be dropped (h266; a closure field too, h323;
one it cannot take apart is lent by an owner the temporary is given,
h329, h330); a field that cannot be copied
moves whole out of a struct literal (h264); an option taken out of a
`Locked` empties its slot (h267); a number, a pointer or a struct is
never passed where another of them is declared (h262, h268, h269); a
payload or a forwarded call result handed back lends the parameter it
came from (h270, h271); and module globals do not race — a global set at
start holds only a type that synchronises itself (h263), a struct or
option global is `unsafe`-only (h272), and safe code may not hand an
`s` global a string to own (h273; §1).

Modelling closures for the mechanized proof (`formal/`, phase A2) found
seven more (h274–h280), all of one family: a closure that changes a
binding it captured, run where something else holds a view of that
binding. A closure handed to a call beside the binding itself, a borrow
of one of its elements, or another closure that captured it (h274–h277,
h280) — inside the callee the two are unrelated names; a closure that
runs a captured closure did not carry what that one does (h278); and a
closure that captured both a `Vec` and a view of it, growing the one and
reading the other (h279). They are closed by the exclusive-call rule
below, extended to closures.

Modelling the *handing* of such closures to calls then found an eighth
(h285): a closure holding a view of a `Vec` it captured across a call to
one of its own closure *parameters*, where the caller hands that parameter
a closure that re-enters and grows the `Vec`. Running a *captured* closure
carries its effect onto the enclosing closure (h278), but running a
*parameter* carried none — a parameter's captures are the caller's to
choose. Checking the compiler against the finished calculus found the same
with the closure behind what a parameter holds: a struct field (h286) and
a `Vec` element (h287), where the closure read out of the parameter was
taken to hold nothing. All three are closed the same way, additively:
inside a closure body, a call to an *opaque* closure — a closure
parameter, or a closure a parameter holds, a field, an element, a closure
a call handed back: one whose captures nobody at the call knows — ends
the views of every binding that closure captured by reference, exactly as
a call that runs a growing closure whose captures are known does (h280).

Making closure types and trait objects generic type arguments found four
(h281–h284): an option or a result of a capturing closure owned nothing,
so handing one back — from a binding, in a struct field, or as
`!( @ i i ) E` — returned an environment the frame had just freed
(h281, h282, h284); and a closure read out of a struct's field did not
own its environment and was tracked only by its captures, so replacing
the field and calling the closure called freed memory (h283). An option
or result of a closure owns its environment now, and a closure read out
of an owner borrows it (§7.5).

Writing a multi-threaded database in safe code (`packages/nurldb`) found
eleven (h288–h298). Shared state: a helper taking a struct that holds an
`Arc` lent its payload unfrozen (h288), and a foreign function writing
through an unmarked `*T` was no change to anything (h289; §6.5). Guards: a
struct holding a lock guard had no drop (h290), and a panic skipped the
drop of a struct whose destructor is written at module end (h291), or
left it registered after it was dropped (h294). The panic journal: a
temporary made in a call's argument leaked when the callee panicked
(h292), a thread kept its last panic message (h293), and a `??` arm
handing its payload out kept the payload registered (h296). Parameters: a
`: ~` copy of a parameter passed `inout` to a function that replaces one
of its fields released the caller's (h295; §2.4). Closures: a closure
replaced through an `inout` parameter was taken for the callee's own —
its new environment freed on return, the old one leaked (h297; §7.5) —
and a closure handing a captured binding to an `inout` parameter took the
binding by value, so a String the callee replaced was released under the
caller (h298; §2.3).

Probing what the standard library's doc comments still asked of callers
(`map_iter`: "do NOT free the map until iteration is finished") found
seventeen more (h299–h315), most of them closures that outlived what they read. A
closure a call returns over an argument it captured stayed usable after
the caller released the argument — in user code (h299) and in the
library's iterators (h300, and h301, where `map_iter` captured a raw
pointer the checker could not see); an option-of-String parameter was
not recorded as captured at all (h302); a nested call's view, stored by
the callee, and an iterator chain over a temporary source held nothing
of what they read (h304, h305); and a closure holding a copy of a handle
it captured by value outlived the handle when the binding was given a
new value — directly (h306) or by an `inout` callee replacing it or a
field of it (h307–h309), or when it was bound and returned by name past
the frame that released the value (h310; a closure literal written in the
return takes its captures over). Lends returned through a join were not
the function's (h311–h314: `lru_get`'s cached value released or read
after an eviction), and a match's scrutinee call took effect after the
arm's first statement, which could read a borrow it had ended (h315).
`map_keys` over owned keys copied each key and
emptied its slot too, leaking the key and corrupting the map (h303;
§7.6). A thread-safety marker asserted by safe code raced an `Rc`'s count
(h318: a positive marker is `unsafe` now, §3), and the heartbeat thread
of dist/heartbeat.nu grew a membership table the data plane grew too,
under a lock nothing made the caller take (h319, §6.5). Fixing
`std/pool.nu`'s checkout guard (Agora #73) found more: a destructor —
a drop hook or a `% Drop` impl — that stored a field of its receiver that
cannot be copied into a literal, a container or another field moved it
there without emptying it, and the receiver's drop glue released it again
(h322); a local struct's such field did the same (h324–h326), and a
returned literal holding one released it with the local on the way out
(h327) — the field is lent, as a parameter's is (§7.6) — and an outer
block's binding given one out of an inner block's struct went on
borrowing it after that block dropped the struct (h328). A field read out
of a call's result was nobody's when the read could not take it apart: a
closure field (h323: it leaves the temporary as h266's handle fields do,
its environment the read's own; §7.4), any owning field of a struct with
a `% Drop` of its own (h329), and a field that cannot be copied (h330) —
the temporary leaked and its destructors never ran. Such a temporary now
gets an owner for the rest of the scope, as h233's enum does (§7.6).
Working agora #66 found the borrow checker's view of a binding read out
of a field (`: String n . h name`) empty: the right-hand side's reads went
with the row before the binding's, so the borrow borrowed nothing and
outlived its struct handed to a `sink` (h331) or given a new value
(h332) — and a library handle's copy made that way outlived its struct
taken by a thread (h333, the shape #66 was found with). It borrows the
field's path now (§7.6). The rest of #66 is the thread rule for library
handles (§6.5): a thread's capture of one the spawner kept (h336), a
parameter (h337), an `Arc` of one (h338), a closure capturing one kept in
an `Arc` (h339) or sent on a channel (h340), and a closure several
threads run changing what it captured (h342: a route handler pushing to
a `Vec`). Making the standard
library's shared handles honest for it found `tcp_close_listener` then
`tcp_accept` reading the freed socket record on one thread (h341): a stop
now keeps the record until the last owner, and closes the fd only once no
accept is in progress. Making the MCP task store thread-safe for it found
the store handing out a task as a bare address, which its eviction at the
cap or a sweep past the TTL freed under a kept handle (h343): a task
handle (`McpTask`) is now one owner of its task. A trait object answered
Send and Sync for whatever it boxed, an `Rc` among them, because its
type has no field to walk (h344): it now crosses only when its trait
declares `: Send` (and is shared only with `: Send Sync`), a promise
every impl is held to. Closing #121 — the
copies a crossing to another thread may leave behind (h349–h357), checked
at run time (§6.5) — found four ownership holes on one thread: an `inout`
parameter given a binding read out of a field (h345) or a closure's
capture (h346) stored the value as is, two owners of one buffer; a
closure's `inout` parameter given a fresh value dropped it on return
(h347); and a binding read out of a library handle field, consumed, left
the field empty — a null handle the struct was still read through (h348).
An `inout` parameter is given a copy of a binding whose value another
owner keeps, is never an owner of its own, and a field viewer of a
library handle takes its struct with it (§7.6). A `% Sync` marker on a
container vouched for its value too: an `Rc` in a `Locked` in an `Arc`
crossed to every thread (h358). And a function whose only panic was an
index past the end leaked its bindings under `recover` (h359): the
journal's elision took the runtime's index panic for a call that cannot
panic. Meeting the trait object's promise, the check missed what a
`%Trait` of a `: Send` trait boxed (h360): its vtable now carries the
boxed type's check. And a value with a destructor moved on — into a
literal, a `sink` parameter, a closure, a `dyn` box — was dropped once
more by a panic later in its scope (h361–h363): its journal registration
had read its drop flag when it was made, and now reads it when the panic
drains (§7.2). Making `arc_get` lend a trait object's payload (§7.7)
found the checker taking a method called through a trait object for one
that changes nothing: an `inout` receiver writing the shared box
(h364), an impl replacing what a view read (h365), a helper handing its
parameter to such a method (h366). A `dyn` call is now summarised as the
union of its impls. And a binding that only borrowed its value, handed
`inout` to a callee that gives that parameter a new value, released the
value under its owner (h367–h370). It is now refused, and a `: ~` copy
of a `% Drop` struct takes its owner's drop flag, so the replacing call
makes it the owner (§7.6). nurldb's tests then found a `?` statement
whose arm ended in an assignment from a join (`= lo ? c ( f ) ( g )`)
dropping the value `lo` had just received as the statement's discarded
value (h371, h372): an assignment has no result, so the arm has nothing to drop.
Reading the target after the assignment follows the ordinary borrow rules.
A join that hands a binding its own value back (`= x ? c x ( f )`) had x
drop it first (h373, h374): where such a join lends, the value is copied
in. And a closure's env was not in the panic journal (h375–h377): a
literal handed to a call, a bound closure, a struct literal's closure
field; each function's closure bindings are now one frame-table entry,
and an argument's closure and literal fields are journaled while the
call runs (§7.2). Converting `UdpSocket` to a handle with a drop closed
its use after `udp_close` and its leak (h382, h383), and probing the
temporaries such a conversion leans on found a view of a call's
temporary argument kept past its statement leaving the temporary owned
by nothing (h378–h381): such a view is rejected (§1, Temporaries). On
the way, a closure returned over a parameter in a spelling the summary
missed (h384–h388) was found and closed (above), and so were a field
handed to a callee that takes it from a binding that cannot give it
(h389–h404) and a field a closure assigned through its by-reference
capture (h405–h407), an option parameter's payload handed back
(h408–h415), a loop's container released in its body (h416–h420), an option kept
by a callee (h421–h423), and a field of a call's lent result handed to a
`sink` (h424–h425); after 0.80.0, h426–h936 (§6.2).

The rules that carry it:

- **An owned value moves.** Storing it into an aggregate, an Option or a
  container, sending it, returning it, handing it to a `sink` parameter
  or capturing it in a closure another thread runs moves it. A later read
  of the old name, or of a name it moved out of on *some* path, is an
  error. A value with nothing to release is copied.
- **A read that does not take ownership is a borrow.** `vec_get`, a field
  read, a match payload of a borrowed value, and a call result the callee
  lends all borrow from their source. A borrow can be read and passed on,
  never released, stored as an owner or sent. It ends when its source is
  moved, released, reassigned or has the field replaced; any read after
  that is an error. A borrow of a borrow borrows from the original owner.
  Handed to a call that may drop its elements, the source ends the
  borrows of what was read out of them, and of anything else it cannot
  tell apart. A copy of a binding's own value (a field of it, or all of
  it handed back by a call such as `( id v )`), or of the value the call
  went through (`: LogBuf b ( wguard_get g )` beside the field viewer
  `. b buf` that the push goes through), still reads what it did: its
  handles stay where they were (agora #118). A field viewer of an element
  is not one: the handle it copied went with the element (#267).
- **A view also ends at reallocation.** `string_data`, a `Slice` and
  whatever holds one are views of the buffer and end at any mutation that
  may reallocate it (§2.10), wherever the view has travelled.
- **A call is exclusive.** A container a call may change cannot also
  reach it as another argument — the same owner twice, or a view or
  borrow of it: inside the callee the two names are unrelated (§2.4).
- **Running a closure is what its body does.** A closure that changes,
  reallocates or drops elements of a capture ends the views and borrows of
  that capture where it runs — called directly, or handed to a callee that
  may run it (§2.11) — and one that runs a closure it captured does what
  that one does. Such a closure is a route to the capture: no other
  argument of a call it is handed to (or of the call of it) may reach the
  capture — the binding, a view or a borrow of it, a closure that captured
  it — and it may not itself hold a view of what it changes.
- **A part of a temporary is a copy.** An element borrowed out of a call's
  fresh result (`( vec_get [String] ( mk ) 0 )`) is copied before the
  temporary is dropped; one that cannot be copied is an error naming the
  fix — bind the container to a name.
- **A view of a temporary stays in its statement.** A call's result that
  may view a temporary argument (`( string_data ( mk ) )`) is used inside
  a call that consumes the view; kept past it — bound, returned, assigned,
  stored, taken by a join — it is an error naming the same fix (§1,
  Temporaries). A `?` / `??` join with an arm that owns its value is such
  a temporary too (`( string_data ?? ( vec_get v k ) { T x → x F _ → (
  string_new ) } )`): bind the join first (h731, h732).
- **A container keeps what it is handed.** A view stored in a `Vec`, used
  as a map key or handed to a function that keeps its argument may live no
  longer than its source.
- **Threads and fibers.** A closure run on another thread or fiber moves
  its captures. Handles whose copy is a share of one object (`Channel`,
  `Mutex`, `Arc`, `Locked`, `HttpServer`) are captured as a share of their
  own, so both sides keep using them and either may end first. State
  threads share and change is a `Locked`; an `Arc`'s payload is frozen
  once made (§6.5).
- **Raw memory only in `unsafe`** (spec §3.3d): a raw pointer taken by a
  call or handed back by one, a primitive that reads or writes as far as
  its caller says (`memmem`, `fwrite`, `nurl_str_at`), a C `FILE*`. A
  string (`s`) in safe code is NUL-terminated, or null — and a null string
  reads as the empty string.
- **Allocation sizes are checked.** A count whose byte size cannot be
  represented panics before anything is allocated.

`vec_get` and its kin are specified as returning a borrow of the element.
Every verdict is independent of the order in which functions are defined:
a question that depends on a callee is answered once the whole module is
compiled.

### 6.3 Conservative, with a fix in every message

The rules decide from the program text, so they reject some programs that
would have run correctly. That is the price of a guarantee that does not
depend on the program's inputs. Each diagnostic names the rule, the line
where the value moved or the borrow ended, and a change that satisfies
the rule. A rejected program that has no reasonable fix is a rule to
refine: report it at https://github.com/nurl-lang/nurl/issues.

### 6.4 Trusted computing base

The guarantee rests on a surface that is trusted rather than checked:

- **`unsafe` functions.** Each one vouches that it is memory-safe and
  leak-free for every caller. A `raw` function (spec §3.3e) vouches for
  nothing itself: each `unsafe` caller vouches for its call.
- **`unsafe % Send` / `unsafe % Sync` assertions** on types whose safety
  the compiler cannot see (§3, §6.5).
- **Foreign-function claims**: the `in`, `sync` and `nocapture` markers
  on a foreign declaration's parameters (spec §7.2). `sync` is a
  data-race claim about the C function: that it changes what it is
  handed only atomically or under a lock of its own.
- `nurlc --unsafe-report` lists all three as a program contains them
  outside the standard library, one `file:line` each — the whole surface
  a reviewer of that program has to trust.
- **The standard library and the runtime.** Their raw code, the `Rc`
  cycle collector and the panic journal included, is the base every safe
  program stands on. Raw code is what the base holds, not every function
  of a library file: a library function whose signature and body use no
  raw memory (no pointer type, no cast to anything but a number or a
  bool, no field or literal of a sealed representation, no call to a raw
  primitive, a foreign function or a library internal that is not itself
  safe code - a file-private helper whose body is safe is a safe call,
  AGORA-1332 -, no global that owns what it holds) is safe code, held to every rule a program's
  function is (AGORA-1114). A library function that trusts its caller's
  pointer or length (`slice_from_raw`, `vec_borrow_raw`, `vec_set_len`,
  `nurl_str_at`, …) is `unsafe` to call (§6.2). Its storage — an
  allocator block, a collection's buffer, the runtime's scratch — is
  aligned to 16 and no more, and the layout the code relies on is the
  compiler's: a handle's payload is read at its field's address, never a
  fixed offset, and an access to a type aligned above 16 (one holding a
  `v256` or a `v512` by value) claims 16, not its own 32 or 64 — an
  aggregate of that kind is read field by field, so no later fold of the
  read can claim its fields' own alignment again — and no aligned vector
  move meets a block ≡ 16 mod 32 (formal B12,
  `formal/B/Layout.lean`; AGORA-1066). A raw routine whose storage is
  aligned less than that says so at compile time:
  `( mem_align_at_most [A] 8 `op` )` refuses an `A` aligned above 8
  where `op` is instantiated (the packed `Vec` layout,
  `vec_with_cap_packed` / `vec_split_off_packed`). A handle reaches its
  payload at `( mem_offset_of [( RcBox T )] value )` (and `ArcImpl`,
  `RcImpl`): the header rounded up to the payload's alignment, from the
  layout, never a fixed 8, 16 or 24.
- **The standard library's marker assertions and foreign claims**, in
  both directions: a `% Send` / `% Sync` it writes (`Mutex`, `Locked`,
  `RwLocked`, `Channel`) is trusted as the program's is, and so is each
  `% NotSend`, `% NotSync` and `% Frozen` it must not leave out — a read
  guard not marked `% Frozen` (stdlib/std/rwlock.nu `% Frozen RGuard {}`)
  would lend a value other threads read as a mutable one, and a
  connection handle not marked `% NotSend` would cross threads. The same
  holds for the `in` / `sync` / `nocapture` of its foreign declarations
  (`nurl_rc_share sync *u p`: the count is changed with an atomic).
- **The compiler itself.** A program accepted in violation of §6.2 is a
  compiler bug (§6.6).

### 6.5 Threads, and how this compares to Rust

The model uses Rust's vocabulary (move, borrow, readers XOR writer) for
ideas that are genuinely analogous, but the mechanics differ:

- Ownership is single-owner with scope-bound drop. There are **no
  lifetimes** in types, no lifetime parameters and no lifetime syntax.
- A borrowed value stored into a struct, an Option or a container is
  copied into it (§7.6). A view (`string_data`, a `Slice`, a raw string
  in a value) may be stored there too, captured by a closure, kept in a
  global or returned: it stays a view of its source wherever it goes and
  ends with it (§2.10, §2.13). A struct Rust would give a lifetime
  parameter, like protobuf's `ProtoReader` over a `( Slice u )`, needs
  none. A value that must outlive its source is an owned copy, an `Rc` /
  `Arc`, or an index into an owning container.
- `in` / `inout` / `sink` are call conventions resolved per call, not
  reference types.
- Leaks are part of the guarantee. Safe Rust permits leaks
  (`mem::forget`, `Rc` cycles); in NURL `mem_forget` is `unsafe` and `Rc`
  cycles are collected.

**Shared mutable state.** Three handles carry it between threads, each
`Send` and `Sync`: a `Locked T` (one thread at a time; `locked_await`
waits on it until a closure says it is done), an `RwLocked T` (many
readers or one writer) and an `Atomic` (one word, changed only with atomic
instructions). A read guard is `% Frozen`: what it lends — the value, a
`Slice` of a `Vec` in it — is read-only, checked as an `Arc`'s payload is
(§9.13 of the spec), and a struct holding one is frozen in the same way.
A holder — a thread, or a fiber, which may move between threads — may
read a lock it already reads (the second guard is counted, so it never
waits behind a writer queued for the first); asking for one it holds for
writing, or to write one it reads, panics rather than wait for itself.
A `PFile` reads and writes at an offset, with no shared file position, so
threads share one too. A guard is a value like any other: dropped at the
end of its scope (a bare block, a block that computes a number, a loop
body), by the unwind of a panic, or when the struct holding it is.

**Send and Sync.** `Send` ("may move to another thread") and `Sync` ("may
be reached from two threads at once") are marker traits
(`stdlib/core/marker.nu`) that the compiler derives structurally over a
type's whole graph, however deep it goes: struct fields, enum payloads,
generic arguments, aggregate members and closure captures. A generic struct is asked through
the fields its instance has (`( Wrap i )` of `: Wrap [T] { ( Rc T ) held }`
reaches an `Rc`), and every type argument is asked as the type that was
written, an option no less than a named type (`( Vec ?( Rc i ) )`).
Four cases are built in:

| | Send | Sync | why |
|---|---|---|---|
| `Rc`, and its `Weak` | ✗ | ✗ | the reference count is not atomic, and a `Weak` upgrades to an `Rc` on the same count |
| `Cell` | ✓ | ✗ | a raw byte buffer with unsynchronised writes |
| a library handle (§7.6) | ✓ | ✗ unless asserted | its copies are one state, changed in place |
| a trait object `%Trait` | ✗ unless `: Send` | ✗ unless `: Send Sync` | its box holds any type implementing the trait |
| a closure's capture by reference | ✗ | ✗ | a pointer into the frame that built the closure, which may end before another thread or fiber runs it |
| everything else | ✓ | ✓ | unless a field says otherwise |

A trait object's type does not say what its box holds, so the trait
answers for it: `% Job [T] : Send { … }` holds every type implementing
`Job` to Send where its impl is (rejected there if it reaches an `Rc`),
and a `%Job` may then move; `: Send Sync` makes it Sync as well (h344).

They are checked where a value crosses: `thread_spawn` and `spawn` (every
capture must be Send — and a closure parameter a function hands to one,
under its own name, another binding's or in a closure that captured it, puts
the same question to each caller's closure where it is built: one that
captures a binding by reference is refused there, AGORA-1220), `chan_send` (the value must be Send), and `Arc T`
(T must be Send and Sync; an `ArcWeak T` upgrades to that `Arc` on another
thread, so it is held to the same, and is as Sync as that `Arc` — a node's
`?( ArcWeak Node )` back-edge may sit in a shared tree). `[T: Send]` bounds are answered by the
same derivation. A marker asserting a container Sync vouches for the container,
never for what it holds: where the Sync question reaches a `Locked`, a
`Channel` or a `Pool`, its value must be Send (one thread at a time has
it), and an `RwLocked`'s must be Send and Sync, wherever it crosses, since
several readers reach it at once (h357, h358; Rust's `Mutex<T>: Sync where
T: Send`).

An `Arc`'s two counts are changed and read with `seq_cst` atomics only, so
handles on any number of threads may be cloned, downgraded, upgraded and
dropped at once. The last drop of an `Arc` no `ArcWeak` was ever made of
takes no locked instruction: the weak word carries one bit, "a Weak was
made of this block", and an owner that reads the count as 1 and then the
weak word as exactly 1 is the only handle there is or can come to be, so
it drops the value and frees the block. That decision, and every other
instruction of the operations in any interleaving, is proven: no handle
of either kind ever names a freed block, the value is dropped once and
the block freed once (`formal/B/ArcSteps.lean`).

A closure's captures are not part of its type, so for closures the
question is asked of the **value**, followed from where the closure is
built to where it crosses: through bindings, struct fields, calls that
return it, other closures that capture it, and parameters of functions
that spawn or keep it. The error is reported where the value leaves,
naming the capture and the line the closure was built on. A closure
whose origin cannot be followed (a `Vec` element, a call through a
closure value) is rejected where it crosses; build it at the hand-over
or take it as a parameter. The following reaches a helper that fills its
caller's container, and a struct or an option holding the closure where
it is put into a container or has the field assigned later (agora #717,
#718; 0.92.0). A closure type that is a struct's field or an aggregate's
member is read by the types its signature names as well:
`: P { ( @ ( Rc i ) ) mk }` does not cross, though a closure that makes
its `Rc` on the thread that runs it captured none.

The derivation can be wrong in two directions, and each has a marker:
`% Send T { }` / `% Sync T { }` assert safety the compiler cannot see
(`Mutex` is what makes its contents shareable), `% NotSend T { }` /
`% NotSync T { }` assert danger it cannot see (a foreign connection
handle). A negative marker outranks a positive one on the same type, and
one on an instance outranks a positive one on its generic: with
`unsafe % Sync W { }`, `% NotSync ( W i ) { }` takes the promise back for
`( W i )` in every rule that asks whether a type synchronises itself (the
crossing checks, an `Arc`'s frozen payload, a change made through a value
borrowed by value). A positive marker is taken on trust, so a program
writes it `unsafe % Send T { }` (§3, §6.4); a negative one, like
`% Frozen`, only adds checks and is safe code.

**Shared mutation.** A closure run on another thread moves its captures,
so the spawner cannot keep using a plain `Vec` a worker was handed — nor
a library handle whose copies are one state changed in place with no
lock (a `PNCounter`, a `TcpConn`, a `Cell`): it moves as the `Vec` does
(h336). A thread's closure may not capture a parameter of one, which its
caller keeps (`sink` hands it over, h337), and a call that keeps a
closure beside a handle another thread takes it from — a channel, an
`Arc`, a server — moves the closure's captures that are not Sync (h340).
Where several threads reach a value at once — an `Arc`'s payload, a
closure kept in an `Arc` or in a handle asserted `% Sync`, such as a
server's handler — what it holds or captures must be Sync, and such a
handle is not (h338, h339). A closure several threads run may not change
what it captured, either, unless that synchronises itself: a handler
that pushes to a `Vec` it captured grows one environment from every
worker at once (h342); it counts in an `Atomic` or keeps the list in a
`Locked`. A change made through a value that synchronises itself is that
value's own, wherever the closure got it from: a handle it captured, one
read out of a struct it captured (`. app jobs`), an element of a captured
`Vec` of them, and any of those handed on by value, through any number
of functions (`( note app k )`, which sends on `. a jobs`). The pass must
be by value: an `inout` parameter is the holder's own storage, where a
new handle would land in memory every thread reads, and a `sink` one
ends the handle for everyone who holds it — and a function that changes
anything beside the handle (a plain `Vec` field of the same struct)
changes the capture as before (agora #639). A change counts through a
handle read out of the value as well: a function that grows an element
it read with `vec_at`, a field it bound to a name, what an accessor
lent it or the payload of a `??` over its parameter changes that
parameter, here and for an `Arc`'s payload (agora #646). A copy is the
code's own to change: a `vec_clone` of a captured field, what a helper
handed back where the helper lends nothing of what it was handed. A
function defined below its caller, and a generic first used there, have
no summary when the call is read; both are judged by the summary they
end with, so `: ( Vec i ) c ( copy_of app )` may be grown and
`: ( Vec i ) c ( same p )`, `same` handing its parameter back, may not
— whichever side of the caller they stand on. One thing is not waited
for: a closure body that gives such a local another value further down
(`= c …`, an `inout` argument, an inner closure assigning it) is judged
as if every call it made handed back what it was given, for the handle
the local holds at a change is then no longer the one it was bound to
(agora #639). Giving a
capture away is a change too, whatever the capture's type: a body that
hands a value it captured to a `sink`, or to a callee that takes it
over, can run once, and its environment marks the value taken with a
plain flag that two threads would read together, so the closure is
refused where several threads may run it (agora #648). A thread's own
closure, which one thread runs once, may give its captures away. Share
handles used on both sides are the ones asserted
`% Sync` — `Channel`, `Mutex`, `Arc`, `Locked`, `RwLocked`, `Atomic`,
`PFile`, `Pool`, and the handles servers share (`TcpListener`,
`HttpServer`, `QuicServer`, `H3Server`, a router's `Route`, a cluster's
`RpcEntry`, an MCP `McpTaskStore` and its `McpTask`s), each with the reason beside its
marker — and a handle made only of `Arc`s and such handles (nurldb's
`Store`), whose fields answer. They answer for a handle written in
checked code. One whose API is raw code — every standard-library handle,
a program's own with an `unsafe` drop hook — keeps its state where its
fields do not say (a `BufReader`'s copies are one buffer and one position
in a counted block its functions refill in place), so it answers by its
mark alone: unmarked, it moves into a thread's closure as a `Vec` does,
an `Arc` whose payload holds one does not cross, and the crossing check
below counts its shares; two threads that read one stream keep the reader
in a `Locked`. And sharing a handle is not changing through one value of
it: a handle of the program's own with a plain `Vec` beside its `Arc`s
may be used on both sides of a spawn — each share has a `Vec` of its own
— but the one a closure several threads run captured is one `Vec`, and a
change through it is a change of the capture unless every part of the
handle orders its own changes. What these rules grant an `Arc` they grant
the standard library's: a type of the program's own with that name is a
struct like any other — to the crossing check below as well, which
counts the shares of a handle of that name as it counts any other's
(agora #639).

**The crossing check.** Moving a handle whose copies are one state is
sound only if no other owner of that state stays behind, and a copy is
made by any store of a borrowed handle into an owner — a literal storing
`. h c`, a `Vec` push, a closure capture — or by an explicit
`PNCounter_share`, so the checker cannot follow every one to the move.
The crossing checks at run time instead (agora #121): `( mem_send_check
[T] x what )` walks T's graph — fields, payloads, `Vec` elements, a
container's contents through its `S_sendck` hook (`HashMap`, `Set`,
`Deque`, `BTree`, `Box` have one), a closure's captures through its
environment's descriptor, a trait object's box through its vtable, a
handle's state — counting how many places in
the value hold each such handle's counted block, and panics, naming the
crossing and the handle, if a block has more owners than that: an owner
left on this side. Several owners of one state that all go along cross —
a node's transport and the job node beside it holding a share of it — and
a block's state is walked once, however many places hold it. It compiles
to nothing for a T that reaches none, and costs a load and a table entry
per handle for one that does. The standard
library's crossings call it: `thread_spawn`, `thread_spawn_owned`,
`spawn`, `spawn_owned`, `spawn_joinable` (before the thread copies the
environment), `chan_send`, a pool taking a value back, and a `Locked`:
every value going in (`locked_new`, `locked_set`, `locked_restore`), the
value again after a closure ran on it under the lock (`locked_with`,
`locked_update`, `locked_apply`, `locked_await`), checked before the lock
is let go — a failure panics under the lock, as a panic in the closure
does — and `locked_get`'s copy, which for such a handle is the same state
and is never handed out. A panic under the lock — the closure's, a
destructor `locked_set` runs, a handle's `_clone` in `locked_get` —
caught by a `recover` lets the lock go on the unwind (the lock an
operation holds is a journaled record of its frame), and so does one in
`mutex_with`'s body; a pool's place reserved for `make` goes back the
same way. One exception keeps the guarantee: for a T that can hold a
handle whose copies are one state (`mem_send_checks [T]`), a panic before
the operation's check has passed — the closure's, the `_clone`'s, the
check's own — keeps the lock held, as every panic under a lock did
before. The code under the lock may have left a share of the state
outside, which only that check would have refused; letting the lock go
would hand the state to the next thread while that share still changes
it. The value is left as the code that panicked left it: every store
into it is whole, so it is a value of its type, and any invariant kept
across several stores is the program's. There is no poisoning: no later
operation has to answer for an earlier panic (AGORA-1085). An `RwLocked` needs no check: its value is
Sync, so it holds no such handle (above). The checker keeps its part: the
binding a moved handle came from, a parameter of one (h337), and a
binding read out of a field of one (h356), whose struct goes along, are
dead past the crossing — what is left behind is only ever a copy the
check sees. A trait object's type does not say what its box holds, so
its vtable does: an impl of a `: Send` trait — the only trait objects
that cross — whose type reaches such a handle puts that type's check in
the vtable's last slot, and the walk runs it on the box (h360).

*An `Arc`'s payload is frozen once made.* `Arc` makes the reference
count atomic, not the data: every thread holding a clone reads the
payload with ordinary loads. So safe code never changes it, on any
thread — the one that made it included (h213) — and whatever lock it
holds: a `Mutex` the type does not tie to the data proves nothing about
the threads that read it without taking that lock. What a call lends
through an `Arc` parameter is a view of the payload — `arc_get`'s
result, or a helper's over it — and the borrow walk follows it wherever
the rules follow a borrow: into a binding, a borrow of it, a name it is
copied to, a field, an element an accessor lends out of it, either arm of
a `?` or `??`, a match payload. A call that hands one to a parameter its
callee changes — a container mutator, a `String`'s or a map's, a helper
of the program's, at any depth — is the error, reported at that call;
summaries that close only after every body is compiled (writes through
raw pointers) are waited for, and the verdict is reached on the final
ones (h212). `arc_set`, which replaces the payload, is for `unsafe` code
only. A payload whose type synchronises itself (asserted
`% Sync`: `Mutex`, `Channel`, `Locked`) is changed through its own
operations, and so is such a value the payload holds — a `Channel` field
of the struct in the `Arc`, used where it is read or by a function the
payload is handed to by value (agora #639); the fields beside it stay
frozen.

*State threads share and change is a `Locked [T]`* (stdlib/std/thread.nu):
a shared handle of its own over a mutex and the value, reached only
through `locked_with` (runs a closure on the value with the lock held),
`locked_get` (a copy), `locked_set`, and `locked_take` / `locked_restore`
(the value checked out to one thread to change in place, every other
operation waiting until it is back). The lock that guards the data is
the one its type names, so no lock is counted and none can be forgotten.
State one thread changes is an `Rc`; a value built first is shared whole
with `arc_new`.

*A lock beside the data is not a lock on it.* A library handle whose
state is changed in place with no lock of its own, handed to a thread
together with a `Mutex` its caller is asked to take around its own
changes, is a race the first caller that forgets writes: nothing ties the
mutex to the state. `dist/heartbeat.nu` was that shape — its thread read
the membership table under a caller-supplied mutex (h319). The thread
holds only what it needs now, in values that synchronise themselves: the
node's liveness (`pktable_liveness`: a copy of the self pubkey and the
table's incarnation, an `Atomic` every copy of which is the same word),
and the table is `% NotSend`. State a thread must change with its
caller is a `Locked`; state it only reads, a copy or an `Atomic`;
`mqtt_listen` takes its client over (`sink`), since its thread is the
client's only user.

### 6.6 How the guarantee is checked

The guarantee is a property of the rules. The compiler's implementation
of them is tested continuously:

- **Mechanized soundness proof (Lean 4).** The ownership and concurrency
  calculus (`formal/`, `./check.sh`) is mechanically proven sound in Lean 4
  with zero `sorry`, on Lean's standard axioms only: `A2.memory_safe`,
  `A2.no_leak_end` and `A2.no_leak_panic` in `formal/A2/Soundness.lean`,
  and `A3.claim`, `A3.claim_made` (in full: `A3.claim_full`, `A3.claim_made_full`) in `formal/A3/` — well-typed programs
  never get stuck on a use after free, a double free, a dangling borrow or
  view or an out-of-bounds access, have no data race across threads, and
  leak nothing at exit, on the panic path too. The calculus covers owned
  values, moves and drop flags, borrows and views, `inout` with its bounds,
  structs and enums, closures and trait objects with their captures (§2.11),
  panics and the drop journal, and concurrent threads (`Arc`, `Locked`,
  `RwLocked`, `Atomic`, channels, `SendCheck` handles, module globals,
  §6.5); `formal/corpus/map.tsv` maps every regression probe
  to the rule that rejects it. See
  [`formal/README.md`](../formal/README.md).
- **Hole probes.** Every way safe code has been shown to break the
  guarantee is kept as a program that must be rejected, or run clean
  under the sanitizers (`tools/fuzz/holes/check.sh`, in CI: no probe may
  still compile and fault).
- **Inverse-oracle fuzzing.** Generated programs that violate ownership,
  nested in every context the language has (`?` / `??` arms, loops,
  defers, closures, generic bodies, trait methods), must be rejected with
  the matching diagnostic.
- **Consistency.** The same situation written in different spellings must
  get the same verdict, and correct controls must keep compiling.
- **Sanitizers.** The whole test corpus, the compiler's self-compile and
  a serving HTTP process run under AddressSanitizer, UndefinedBehavior-
  Sanitizer and LeakSanitizer and must report nothing. These check the
  compiler; a program's safety does not depend on running them.

## 7. Release of memory

### 7.1 Ordinary code does not leak

Auto-drop is exhaustive in straight-line code, across `?` / `??`
branches and through loop bodies: owned strings, slices, `Drop` values,
closures, library handles and owned struct fields at any nesting depth
are released at scope exit. A binding declared in an arm that falls
through is dropped at the end of the arm.

`;` defers are covered as well. Values registered before a defer (which
its body may use) are released after the defer chain runs, and values
registered after it at their normal scope exits. An owned value returned
on one path and not on another is released on the path that does not
return it (spec §5.3).

A defer body's names are its own, as an arm's are. It reads the bindings
in scope at its `;`, and a name it binds is visible inside the body only.
What it binds is released after the whole defer chain has run, with the
values registered before the defer: a defer registered inside the body,
or an older defer reading a holder the body pointed at one of its
locals, still finds it. A path that leaves the function without having
run a binding (an early `^` above it, an arm that was not taken, a defer
body that did not run) releases nothing of that binding, whether or not
a defer reads it; a path that released a value at an early `^` does not
release it again after the defer chain.

A defer inside a loop body runs once, at the function's exit, if its `;`
was reached in any round, and a binding it reads lives until it runs:
every round's. A binding of the loop body that a `;` further down its
block may read is therefore kept from its binding on, not from the `;`:
a way out above the `;` in a later round (a `break`, a `^`, a `\`)
leaves it for the defer. When the next round binds the name again, the
value the round before left in the slot is not released there — a view
of it that the defer still reads, bound in a round that has not bound it
again, would dangle — but parked, and released after the defer chain
with the rest, newest first. The values in sight at the head of such a
loop are kept from the loop's head. Each is released once (agora #655).

Every way out of such a loop enters the defer chain through one label at
the loop's end, which branches to the chain's top as it is there: a `^`
or a `\` above the `;` runs the defers earlier rounds armed, their flags
deciding at run time (agora #670). The defer then reads what the earlier
round left — a binding made below the way out holds that round's value —
and the borrow checker reads it so: the bindings the defer keeps carry
their state and what they borrow across the back-edge and out of the
loop, a `:` that binds one again lets go of what borrowed from the parked
value, and a defer further down a loop around a way out is replayed
there. A view of a binding made before the loop that this round changed
above the way out, read by such a defer, is refused, and so is a defer
there that releases what the `^` hands back.

### 7.2 Panics

A panic jumps to the nearest `recover` frame without unwinding through
the frames in between. Their drops are performed by an **allocation
journal** instead:

- While a `recover` frame is active, every owned value registered in a
  frame inside it is recorded: raw buffers (owned strings, slices, struct
  field buffers), owned bindings together with their drop flags, `sink`
  arguments taken over from the caller, and values with a typed drop.
- A value released normally, or moved out of the extent (assigned into a
  binding the caller owns), is removed from the journal, so the journal
  never releases something twice or releases what the caller now owns.
- An owned binding's drop flag is read when a panic drains the journal,
  not when the binding is recorded: a value moved on — into a literal, a
  `sink` parameter, a closure's capture, a `dyn` box — has its flag
  cleared, and only its new owner releases it (h361–h363).
- A closure binding is recorded with its owner slot, all of a function's
  as one entry (`nurl_jframe_clo_drop`): a panic drops the env of each
  one whose slot says it owns it, as its scope exit would (h375, h376).
- A String / Vec / struct made by a call right in an argument is recorded
  while the callee runs (it is the caller's until the call returns), and
  so is a closure literal or a closure a call returned, handed on as an
  argument, and every owned field of a struct literal argument (h375,
  h377); a
  value whose destructor is written at module end (a struct holding a
  guard) is recorded and forgotten like any other; a value a `??` arm
  hands out as the match's value leaves the journal with its scope.
- A call's result given an owner for the rest of the scope — an enum a
  match takes and nothing binds (h233), a result read for a field it
  cannot give up (h329, h330) — is recorded once, with its drop flag. Read
  again in a loop's condition, the round before leaves the journal and is
  released before the next takes its place.
- On a panic, the values still recorded since the target frame's mark are
  released before the jump, while their frames are still valid.
- A destructor that panics while they are released (a double panic) is
  caught by the same `recover`: each value leaves the journal before its
  drop runs, the second panic releases what is still recorded, and the
  `recover` reports the first panic's message, the cause. With no
  `recover` frame, a panic ends the process before anything is released.
- A function's result is its own until the `ret`. Where a local the
  function drops on the way out may run a destructor, the result is
  recorded for that window: a panic in the local's destructor runs the
  result's destructor, once, and frees what the result owns. (A result
  the caller lent, handed back as it is, is not the function's to drop
  and is not recorded as one.)
- A struct or an enum being dropped by the glue the compiler writes is
  recorded part by part where a part may run a destructor: the fields (or
  the payloads) after the one being dropped are still dropped, in order
  and once each, if its destructor panics, and the box of a payload that
  lives in one is freed.
- An owned slice whose elements may run a destructor is released as a
  `Vec`'s elements are: each element is passed before its destructor
  runs, and a panic goes on with the elements after it, once each. The
  release owns the block from its start: the buffer's own record ends, and
  the block is freed after the last element, whether a panic resumed the
  release or not. This holds for a slice nested in what is released (a
  struct's slice field, in a slice of such structs) as for a binding's.
  A store over one element drops the element it replaces once, by
  value, after the new one is in the slot: a panic in that destructor
  finds the slice whole, with the new element in its place. In a slice
  of closures, the replaced closure's environment is released the same
  way. A zero-size element's destructor runs once per element too.
- A closure's environment being released is recorded the same way: the
  captures after the one being dropped, and the environment's block, are
  still released if a capture's destructor panics; so is the box of a
  trait object whose value's destructor panics. Whether releasing an
  environment can start a panic at all is read off the program — it can
  exactly when the drop method of one of the program's environments can
  — so a binding or a field alive only across such a release keeps its
  record where one may, and a program whose closures capture nothing
  with a destructor of its own records nothing more than before.
- A `Vec` releasing elements that may run a destructor is recorded too,
  as the elements still to go. An element's destructor that panics (in
  the `Vec`'s own drop, a `vec_truncate`, a `vec_clear` or a
  `vec_retain`) does not end the release: the elements after it are
  dropped, in index order and once each, then the buffer and the `Vec`,
  and only then does the panic go on. (`vec_retain` judges every element
  before it drops one, so the `Vec` holds each of its elements once
  whenever its predicate or a destructor runs: a panic in either leaves a
  `Vec` to drop, or to go on with.) The same holds for a `Vec` inside a
  `Vec`, a field or a payload. A
  `Vec` whose elements run no code of the program's own when dropped (a
  `String`, plain data) records nothing: no panic can start in its
  release.
- A `HashMap`, a `Set`, a `Deque` and a `BTree` release their entries the
  same way where dropping a key, a value or an element may run a
  destructor: an entry leaves the container before its destructor runs,
  and the release in progress is a record of the releasing frame
  (`MapRelease`, `SetRelease`, `DqRelease`, `BtRelease`), so a destructor
  that panics does not end it — the entries after it are dropped, once
  each, then the container's buffers, and only then does the panic go on
  (`deque_clear` leaves an empty deque that lives on). A container that
  hands an entry out drops what goes with it last — `btree_remove` and
  `map_remove` the stored key, `btree_set` and `map_set` over an existing
  entry the passed key — with every count final and the value handed back
  still a binding: a key's destructor that panics there leaves the
  container without the entry and usable, and the value is released by
  the unwind. A container of anything else records nothing and runs the
  loop it always did (`( mem_drop_runs_code [T] )`, a constant).
- What a destructor allocates and frees while the journal is drained is
  freed like anything else. The drain keeps the buffers it frees until it
  ends, so an address it has freed is not handed out again while it runs:
  a second release of the same buffer through another registration is
  passed over, and the release of a new buffer never is.

The journal belongs to the thread outside fibers and to the fiber inside
one. The scheduler switches it with the fiber, so fibers sharing a worker,
or moving between workers, never drain each other's extents. A drain in
progress is the fiber's too, with the record of what it has freed: a
destructor it runs may yield, and the fiber then waits while others run
on its worker, or goes on on another worker, with its drain where it left
it. Functions
that cannot reach a panic do not register anything and pay nothing, and
neither does a binding that never owns while it is registered (a
parameter its function does not take over, a value read out of a
container, a temporary a callee sinks): its drop flag is false whenever
a panic could read it, so its registration is dropped when the flags are
folded. One whose flag is always true is registered without a flag.

### 7.3 What a panic does not reclaim

Raw memory managed by an `unsafe` function (§7.4) is never auto-dropped,
so a panic that abandons it mid-scope leaks it, exactly as omitting its
`nurl_free` would. An `unsafe` function that holds raw memory across a
call that may panic keeps it in the caller's frame (`stdlib/std/panic.nu`
shows the pattern).

### 7.4 Manually-managed memory

The compiler does not track memory allocated as raw bytes (`nurl_alloc`
behind a `*T`) or a value given up with `mem_forget`. Both are possible
only in `unsafe` code, which releases them with `nurl_free`. Nothing else
is managed by hand: `string_free`, `vec_free` and the other release calls
on compiler-managed values and handles are optional early releases.

Code that reaches for raw memory rarely needs to:

- **State kept for the program's life** is a module global (§1).
- **A record whose address must stay put** while its container grows is a
  `( Box T )` in the container (`box_ptr` is its address).
- **A buffer a C function fills** is a `( Vec u )` (`vec_data`, then
  `vec_set_len`).
- **A C function that writes a result through a pointer** declares the
  parameter `inout` (`& \`lib\` @ cuMemGetInfo_v2 inout i free inout i
  total → i32`): the call passes the address of a mutable binding, and
  nothing is allocated for the result.

An empty owned string allocates nothing. Every empty copy (`nurl_strdup`
of the empty literal, an empty `nurl_strdup_n`, slice or concatenation)
is the runtime's one shared empty string, which never goes away:
`nurl_free` releases it by doing nothing and `nurl_realloc` grows it into
a block of its own. So `unsafe` code releases an owned string with
`nurl_free`, never libc `free`, grows it with `nurl_realloc`, and writes
nothing past its terminator.

Everything the standard library hands out releases itself. Opaque state
lives behind a library handle over a counted block (`stdlib/core/rcbox.nu`:
`[ owners ][ T ]`, the last owner drops `T`): `Mutex`, `Channel`,
`Regex`, `Rng`, `Bitset`, `File`, `TlsConn`, the QUIC and HTTP connection
state, `ProcChild` and others. Every copy (a struct field, a `Vec`
element, a closure capture, `T_share`) is the same object, and the last
one releases it. The last owner of a `ProcChild` shuts the child down
(pipes closed, SIGTERM, a short grace period, SIGKILL, reaped); the last
owner of a thread handle detaches it unless it was joined. The `*_free` /
`*_close` functions remain as an early release of one owner.

### 7.5 Closure environments

A capturing closure is a value `{ fn, env }` whose environment is one
heap block. The environment is owned by exactly one place at a time,
which drops it:

| Where the closure is kept | Who drops the environment |
|---|---|
| a `:` binding | the binding, at scope exit (each iteration in a loop) |
| a closure or call result passed straight to a call | the call site, right after the call, unless it went into an aggregate literal first |
| a statement whose value is discarded | that statement |
| a function result | the caller |
| a closure field read out of a call's result (`. ( mk ) cb`) | whatever takes the read — the field leaves the temporary, whose rest is dropped there (h323) |
| a struct field | the struct, with its other fields; copying the struct copies the environment |
| a slice of closures | the slice, element by element |
| a container whose element type is a closure (`( Vec ( @ i i ) )`, a map's values, an `Rc`, a generic struct's field) | the container, element by element; copying the container copies each environment |
| an option or a result of a closure | the option, when its tag says the closure is there; copying the option copies the environment |
| another closure's captures | that closure's environment (nested environments form a tree) |
| a `?` / `??` join | whatever consumes the join |
| a fiber, a thread, a signal handler, a sqlite authorizer | the runtime, which keeps its own copy |

Two rules make this sound without reference counting:

- **A place that keeps a closure it did not create stores a copy.**
  `nurl_closure_clone` copies the environment and, through its
  descriptor, the environments of closures it captured. A function that
  stores, captures, spawns or returns a closure argument keeps a copy,
  and the caller's closure stays the caller's. A `sink` closure parameter
  is the exception: the callee takes the closure over.
- **A move clears the source on its own path only.** `: h g`, `= h g` and
  `^ g` hand `g`'s environment on; a path that did not move `g` still
  drops it.
- **A move goes only to a binding that lives as long.** `: h g` in a scope
  inside `g`'s (a block, an arm, a loop body), or after a `;` defer that
  may still call `g`, moves nothing: `h` is a second name of a closure
  `g` still owns, so `g` can be called after that scope, and by the defer.
  A value block whose tail is a closure it bound (`: h { : g \ … g }`)
  hands the environment to what takes the block's value, as `: h g` does.

Which binding owns an environment is told per binding, not per name: a
closure bound in an inner scope under the name of an outer closure, or
bound again under the same name, is released on its own. A `: ~` binding
assigned a closure that is not its own (`= f . h cb`, `= f param`)
releases what it owned and borrows from then on, until it is given its
own again: in an arm, that holds on the paths through the arm only.

Every environment starts with a pointer to a compiler-emitted descriptor
`{ size, drop, clone, … }` (below). `nurl_closure_drop` (null-safe) is what every
owner calls. Releasing an environment by hand is a compile error.
`unsafe` code that hands an environment to C and needs it past the call
keeps a `nurl_closure_clone` and releases that with `nurl_closure_drop`.

A closure run by a thread or fiber moves the bindings it captures into its
environment (§6.2); a handle whose copies are one state is captured as a
share of its own, so the crossing check sees an owner left behind (§6.5).
The runtime keeps its own copy of the environment — or, for a closure
written right in the spawn's argument (a literal, a call's result), the
environment itself: the caller hands it over (`nurl_closure_handover`)
instead of dropping it after the call, and the spawn adopts it in place
(agora #142).

**A closure stored into a struct, a slice, a container or an option owns
what it captured.** A closure made in a function views the `String`s,
`Vec`s and handles it captures, and the options and results that own one:
the function still owns them and drops them at its end. A closure the
function returns — as it is, or inside a struct literal or another
closure it returns — owns them instead: a `String`, `Vec` or handle
moves into its environment, an option or a result is copied in (the
binding keeps its own), and the environment drops and copies them
(agora #458). A closure literal written as an arm value of a `?` or a
`??` the function hands back is returned the same way; a capture the
returned literal also stores is copied in; a capture the body hands to a
`sink` is handed a copy, since the closure keeps it for its next call; and
an option the environment cannot copy (a payload with no Clone, an option
of an option) is refused (agora #463). Stored
into a struct field (a literal's or by `=`, through a pointer too), a
slice of closures, an option or a container's element, the closure may
outlive that function, so the stored
environment copies in what it only viewed: `nurl_closure_adopt` (a
literal's environment, in place) and `nurl_closure_own_copy` (a binding's,
in a copy) switch it to a second descriptor, `own`, whose `drop` and
`clone` cover those captures too (h195). Only a capture with a Clone is
copied in; one without stays a view of the frame's value, which the owner
then depends on (§2.11, h680–h688). A closure the environment captured is
adopted with it, in place — it is the environment's own copy — so what that
closure viewed is copied in too, down the whole tree: a spawned closure that
captured a borrowed closure parameter no longer reads the caller's
`String` after the caller returned (AGORA-1220). The descriptor is
`{ size, drop, clone, trace, own, adopt }`; `own` and `adopt` are null for
an environment that already owns everything it captured and captured no
closure.

**A closure binding reached through a pointer is such a place too.** An
`inout` closure parameter, and a closure binding another closure captured
by pointer, own their environment: a closure assigned there is made owned
(a literal's or a call's environment moves in, anything else is copied),
and the environment it replaces is released. The caller hands one over
owned — a binding that only borrows its closure is copied first — and
owns what the place holds afterwards, a panic in the callee included: a
closure binding's owner slot is a flag, and the environment dropped is
always the one its value holds (h297).

**A closure read out of an owner borrows from it.** A closure binding
that does not own its environment — read out of a struct's field
(`: ( @ i i ) g . s f`), an option's payload (`T g →`), a container's
element (a `vec_get` payload, a foreach element) — is a borrow of that
owner, as a `String` read out of it is: the owner dying, given a new
value, a field of it replaced or its elements dropped ends the binding,
and calling it afterwards is a compile error (h283). `( mem_dup g )` is a
copy that owns its environment. Accessors that hand a closure back as a
result (`vec_at`, `rc_get`) hand back such a copy — a closure result is
always its caller's own — while a foreach element and a `vec_get` payload
are lent, at no cost. (`vec_at` of a local `Vec` the function owns by
name lends too, while the Vec is unchanged; where it is cleared, released
or given a new element while the binding lives, the read is a copy -
agora #552, `closure_read_from_vec_copied_when_changed`.) A closure type as a generic type argument is
written as a type anywhere else is (`( Vec ( @ i i ) )`,
`( vec_new [( @ i i )] )`); in mangled names it is its slug,
`fn1_3_i64_3_i64` (docs/spec.md §4.8).

**Closure parameters are always borrowed.** A call through a closure value
cannot see what the body does with its arguments, so the contract is
fixed:

- the caller keeps what it passes and drops a temporary it made for the
  call right after it;
- what the body stores or returns is a copy, and every closure result is
  owned by its caller — whether the body returns it with `^` or falls off
  its end with it (h217); a raw string it lent comes back a copy (h220),
  and so does an owned slice whose elements hold no view (`[i`,
  `[String`), so a slice the caller made for the call is released after
  it (agora #894);
- a result that cannot be copied has to be the body's own: its parameter,
  its capture, a field of either or what a call lent is rejected (h219);
- a view it hands back (a Slice, a struct of views) may point into its
  arguments, which the call follows, never into what it captured (h220);
- a capture it cannot copy and moves out (into a literal, a container, a
  callee that keeps it) is the env's from then on, so the closure runs
  at most once (h222); one it only reads keeps the closure a view of the
  binding, which does not leave the binding's frame (h224);
- releasing a parameter inside the body is a compile error.

Accordingly, every `*_free_with` (`vec_free_with`, `box_free_with`,
`rc_free_with`, `arc_free_with`, `btree_free_with`, …) *lends* each
element to its hook and then drops the container as `*_free` does. A hook
is for teardown the element type does not do itself (counting, logging,
closing a foreign handle), never for releasing what the container owns.

A `: ~` binding the body assigns, or hands to an `inout` parameter, is
captured by pointer (§2.3): the assignment replaces the caller's value and
drops the old one, and the closure cannot leave the frame. Any other
capture is taken by value, as mutable as its binding.

### 7.6 Drop flags, handles and copies

**Drop flags.** Every owning binding carries a drop flag, and its drop is
gated on it, so a value leaves its binding exactly once whichever way it
goes:

- `: b a` / `= b a` over an owner moves the value: `b` takes `a`'s flag
  and `a`'s is cleared on that path. Over a binding that does not own its
  value (a parameter, a borrow) `b` borrows too.
- A value from a lending call (`vec_get`, an accessor returning what a
  parameter holds) is borrowed; a constructor's result is owned.
- A `sink` argument clears the caller's flag, and the callee drops the
  value unless it moves it on.
- `= a ( make … )` drops the value `a` held first.

**Drop glue.** A `% Drop` impl releases what only it knows how to (a raw
buffer, an OS resource). The fields the compiler manages (`String`,
`Vec`, library handles, values with a `% Drop` of their own) are dropped
after it returns, as a Rust `Drop`'s fields are. A field the impl
released by hand is emptied and skipped, and one it replaces releases the
value it held. A raw `s` field of a `Drop` type belongs to the impl alone.
A function a `Drop` impl hands its receiver to (a disposer) drops that
parameter by its drop glue — the fields, never the impl again — whether
the value reached it from the impl or straight from its owner. A closure
defined inside an impl is its own function, with no receiver to drop.

An enum with a `% Drop` of its own is dropped the same way: its impl,
then the payloads of the variant that is there, as a binding, a `Vec`
element, a struct field or a temporary a `??` matches. It stays whole for
its destructor: a `??` arm is lent its payloads and takes none out of it.
A payload handed back (`^ s`, a join's value, a field of a boxed payload)
out of such an enum, out of any enum held in a field of a local struct,
or out of one bound from a call that answers per call (`: E e ( mk )`,
`E` holding a `% Drop` value), by the function that drops it is the
caller's own copy; a payload that cannot be copied (a `% Drop` value) is
refused there. An enum with no `% Drop` of its own that a binding owns
on every path gives the payload up instead: it moves out, and the enum
drops the rest.

A payload of an enum with a `% Drop` of its own is a view of the enum
wherever it goes, not only by name: a `:` binding of it, a literal or an
option holding it, a value block and a call that lends its argument back
hand the caller a copy too where the function drops the enum, and are
refused there for a payload that cannot be copied (Agora #641; they went
out as they were, and the caller read what the glue had released). A
function that hands such a payload back out of a by-value parameter and
hands that parameter to a `sink` on another path takes the parameter over
(an inferred sink) and would drop what it lent: it is refused at module
end; declare the parameter `sink`.

A destructor that panics is not run again by the unwind: a value leaves
the panic journal before its destructor runs, and while the destructor
runs its receiver's slot is journaled for the drop glue, so a panic inside
it still releases the fields the receiver holds (§7.2).

A `% Drop` type is dropped by its impl wherever it lives: a local, a
`Vec` element, a struct field. A struct holding one is move-only and gets
a compiler-written drop of its fields. A struct with an enum or
trait-object field is move-only in the same way. A `( dyn Trait v )` box
owns `v`: boxing an owned local moves it in, boxing a borrowed value
copies it.

**Handles.** `String`, `Vec T`, owning structs, owning enums (`Json`,
`TomlValue`), Options and results that own memory, and library handles
are dropped, moved and copied by the same rules:

- **Field reads.** A binding read out of a field (`: String n . s name`)
  borrows that field: `s` moved, consumed or given a new value ends it,
  a call changing another field of `s` does not (h331, h332) — a callee
  handed `s` `inout` ends it only when it may replace that field. A store
  replacing that very field hands the binding the value it held, and a
  `sink` handed the binding takes the field over (a String, Vec or
  handle field, emptied where it lives). The field is then moved, as one
  handed to the `sink` directly is (§2.1): using it is an error until it
  is given a new value (AGORA-991). A library handle field left empty
  holds none, so a binding
  read out of one takes its struct along when it is consumed — handed to
  a `sink`, or to another thread — and reading the struct after is an
  error until it is given a fresh value (h348, h356).
- **`inout` parameters.** An `inout` parameter is the caller's binding,
  in a closure as in a function: never an owner of its own (h347). Given
  a fresh value, it drops the value it held; given a binding that owns
  its value outright, it takes that value over; given one whose value
  another owner keeps — a parameter it only borrows, a binding read out
  of another binding's field, a closure's capture — it gets a copy (h201,
  h345, h346). A cursor over it, or what a call lent back of it, is its
  own value and is stored as is.
- **Cursors.** `: ~ cur root` borrows `root`. Consuming the cursor
  consumes `root`'s value; reassigning the cursor releases nothing it
  borrows. A cursor given a value of its own (`= rest ( nurl_str_slice
  rest … )`) owns that value on the paths that gave it one, and where
  those paths meet the ones on which it still borrows, it may own its
  value: reassigning it then releases that value, so a copy taken from it
  before (`: s nm rest`) ends there, as a copy of any owner given a new
  value does. Read the copy first, or make it a value of its own
  (`( string_from nm )`). A field given a value through the cursor (`= .
  cur name …`) is the cursor's own in the same way: reassigning the cursor
  releases it, so a view of it taken before ends there.
- **Handovers by name move.** `= b a` and an immutable `: T b a` out of a
  binding that owns its value — a String, a Vec, a struct, an option, an
  owned slice — move it where they run (§2.2): `b` takes `a`'s drop flag
  (a slice's buffer, `a`'s slot left empty), and `a` drops nothing until
  it is given a new value. Nothing is handed over later, so the order of
  the lines in a loop body does not matter. A handover out of a borrow
  copies the borrow, and a `: ~` binding of a name is a cursor.
- **A lend of a whole owner takes its old value.** An immutable `: String
  k ( id s )` (a String or a Vec, the owner's own type, from a call that
  hands that argument back whole) is a borrow of `s` until `s` is given a
  new value. There `k` takes the old value over and owns it from then
  on, as the generated code hands it the old value by its buffer's
  identity. That holds when `k` is the only live binding the code links
  to `s`. With two or more linked, a `: ~ k`, an `= k ( id s )` (which
  links nothing, agora #881), or an `inout` parameter (§2.2, agora #886),
  the new value ends `k`, as before (AGORA-1003).
- **Stores move.** A value stored into a literal, a field or a container
  element leaves its binding. A parameter stored that way makes the
  function keep its argument, which the caller hands over like a `sink`.
- **Borrowed values are copied into owners.** A borrowed value (a `vec_get`
  payload, a field read, a join) stored into a literal, a field or a
  keeping parameter is deep-copied, so the new owner and the old never
  share a buffer. A literal returned as is lends instead, and so does a
  field written back where it was read.
- **A slice owns its elements.** An owned slice (a slice literal, a
  slice-returning call's result) whose element type owns something owns
  its elements as a `Vec` does, and as a slice of closures owns their
  environments (§7.5): freeing its buffer drops them. A slice literal
  takes a fresh element as it is and copies any other in — a binding
  too, which stays its own owner. What its elements view, it holds: a
  raw string element, or a struct element with a view field, is a copy
  of that view, so the slice borrows from what the view points into,
  as a struct literal of it does (`: [s sl [s | w ]` is a view of w's
  source; agora #930). An element store (`= . sl k v`) drops
  the element it replaces, takes a fresh value as it is and copies a
  borrowed one; a binding stored there is refused (store a copy). An
  element that cannot be copied must be a fresh value.
- **A loop element kept by a callee is copied.** `~ x t { ( vec_push
  keep x ) }` hands `keep` a copy and the element stays `t`'s; only a
  callee that takes the element itself (a `sink`) empties its slot, and
  the loop then takes `t` over: nothing reads `t` again before it is
  given a new value (§2.5).
- **A handle's copy hook makes a value of its own.** A library handle's
  `S_clone` or `S_share` makes every copy of an `S`, so it may not hand
  back its argument or a part of it (`^ x`, `^ @ S { . x v }`): it
  returns a counted share of the handle's block (`shared_clone`,
  `arc_clone`, `rc_clone`, `rcbox_share`) or a copy of each field. A hook
  that hands its argument back is refused where it is written: every copy
  would be a second owner of one value (agora #334).
- **Fields.** A field of an owned struct handed to a consumer is emptied
  in the struct, so the struct's drop skips it — and so is one of a
  `vec_get` element (in its slot), an option's payload (in its owner), a
  cursor (in the binding it reads) and an `inout` parameter (in the
  caller's struct). A binding that only borrows its struct — a `vec_at`
  copy, a binding read out of another's field — would have the field
  emptied only in its own copy, and so would a closure's capture: handing
  such a field to a callee that takes it is rejected, since the owner
  still holds it (h394–h400). A field returned out of a
  struct this function owns is copied (or moved, into a returned
  literal).
- **Call results.** Whether a call returns an owned value or a borrow of
  an argument is taken from the callee's summary. A function that lends
  on some paths and returns a fresh value on others answers per call, at
  run time. A binding bound to such a call, and a `??` payload matched
  straight out of one, borrows the argument and may own its value
  besides: on the calls that handed the value over it is released with
  the binding (or at the end of the `??`), so a view of it may not be
  handed back or stored where it outlives the binding, and the payload
  may not be wrapped in a returned literal (`^ @ ?S { T e }`) — hand the
  call's result back as it is. What a function hands over counts every
  value a `: ~` binding it returns was ever given: a fresh value assigned
  over a lend, one filled in through an `inout` parameter or by a
  closure, or one given in an earlier round of a loop makes the function
  answer per call, and a binding whose every value is a lend, or holds
  nothing, still lends. A borrowed binding handed back by name (`: S e (
  vec_at [S] va 0 )`, then `^ e`) goes out as it is only from a function
  whose own returns answer per call; from any other the caller gets a
  copy (agora #594, #679).
- **Values that cannot be copied.** A `% Drop` value with no clone (a
  sqlite `Database`, a `Statement`) read out of a parameter is lent, and
  so is one read out of any field — of a local, or of the value a
  destructor is dropping: the struct still drops it, and a `% Drop` value
  has no empty state to leave in its place (h322, h324–h327). A returned
  literal hands one back only lent by a parameter, as `^ . p f` does, and
  a binding may not borrow one past the block its struct is dropped in
  (h328).
- **Views.** A `~` loop's element, a binding of a field read
  (`: D e . h inner`), a binding of a binding that owns nothing
  (`: D e p`) and a `??` payload of any of them are views: the value
  stays where it is, with the owner that drops it. A view is never the
  function's to hand over. Handed back (`^ x`, `^ @ ?D { T x }`) out of a
  parameter the caller keeps, it is lent, as `^ p` and `^ . p f` are: the
  call answers "lent" on that path, and the function's return summary
  names the parameter, so the caller's binding borrows from its own
  argument. Out of anything else (a local or a `sink` parameter, released
  on the way out) the caller gets a copy, and for a value that cannot be
  copied the `^` is an error. Stored into another owner, a view that
  cannot be copied is an error too (agora #635).
- **A literal handed back with a borrowed field beside a field of its
  own** (`^ @ P { . h name ( string_from … ) }`) copies the borrowed
  field, so the literal owns every field; with every field borrowed it
  stays a lend and nothing is copied. A borrowed field that cannot be
  copied beside a field of the literal's own is an error (agora #635).
- **An `in` parameter handed back in a literal** (`^ @ K { p }`, `^ @ E {
  V p }`, a literal nested in one, or in an option or a result literal:
  `^ @ ?K { T @ K { p } }`) is lent, as `^ p` is: the caller keeps its
  argument, and the result borrows it. That holds for a value that cannot
  be copied as well, since nothing is copied. Beside a value of the
  literal's own (`^ @ P { p ( vec_new ) }`) the literal takes the
  parameter over instead, because a struct is dropped whole: the caller
  hands its argument in. So with several parameters named whole of which
  the function takes one over (a `sink`, or one it consumes on another
  path, through a callee compiled later too, by that callee's verdict):
  the literal takes them all over. A function lending on one path and
  handing over a value of its own on another answers per call, as `^ p`
  beside `^ ( mk )` does. A function that is meant to
  take its argument over says so with `sink` (D4c, AGORA-995).
- **A local handed back whole through a call** (`^ ( id s )`, `^ ( wrap
  s )`, or `: K k ( wrap s )` and then `^ k`, where the callee hands its
  argument back whole) leaves with the result on the runs the call lent:
  nothing is copied, `s` is not released, and a value that cannot be
  copied is not refused. This applies where the callee is compiled
  already and lends on every return, or answers per call. It does not
  apply under a `;` block, which still reads `s`, or in a closure's body
  (AGORA-995).
- **A call's result read for a field it cannot give up** — the struct has
  a `% Drop` of its own, or the field cannot be copied — gets an owner of
  its own for the rest of the scope, which drops it, and the field is lent
  out of it as a local's is (h329, h330); a field a read can take apart
  leaves the temporary instead (h266, h323).
  Where a copy would be needed (stored into an owner, handed to a keeping
  callee), compilation stops with an error naming the type.
- **A slice a call made, read for a field** (`. ( mk ) 1`, `. ( mk )
  length`, `. ( mk ) k`), is released after the read where the call's own
  answer says the slice is the caller's. A read of a String or Vec
  element out of it takes a copy on those runs, which the read then owns.
  A read of `ptr` keeps the slice, since what it reads points into it
  (agora #925).
- **Joins.** A `?` / `??` yielding an owning value hands its binding what
  the chosen arm owned; an arm that yields an outer binding lends it, and
  an arm that ends in a lending call lends what that call does — returned
  from a function, the function lends it (h311).
- **Returns.** A returned binding that does not own what it holds is
  copied on the way out, so the caller always owns the result.

**Ownership primitives** for library code:

| Call | Meaning |
|---|---|
| `( mem_take x )` | `x`, read out of a container by hand, owns that value from here on (`vec_pop`, `vec_remove`); `unsafe` only |
| `( mem_put_back x )` | the next store of `x` through a pointer writes back a value read from that slot; the container keeps owning it; `unsafe` only |
| `( mem_dup x )` | an owned copy: deep for an owning value, the value itself otherwise; it holds the views `x` holds (§2.13) |
| `( mem_forget x )` | gives up `x`'s value without releasing it; `unsafe` only |
| `( mem_drop_range [T] data from to )` | drops the elements `[from, to)` of the buffer at `data`, which their container has given up, in index order (`vec_truncate`, `vec_clear`, `vec_retain`); one whose destructor panics does not end it (§7.2); no code at all for a `T` that owns nothing; `unsafe` only |
| `( mem_move_drop [T] a na b nb w v )` | moves the `na` elements at `a` and then the `nb` at `b` (a ring's second run) into a buffer of the release's own, writes `v` to the count word `w`, and drops them from the buffer in index order (`vec_clear`, `vec_truncate`, `vec_retain`, `deque_clear` for a `T` whose drop runs code of the program's own: a destructor that pushes into the container shares no slot with the release, Agora #709); the buffer is the runtime frame's own stack where the elements fit (512 bytes), the heap past that (Agora #748); one whose destructor panics does not end it, and a heap buffer is freed either way (§7.2); `unsafe` only |
| `( mem_drop_runs_code [T] )`, `( mem_drop_runs_code [K V] )` | a constant: may dropping a value of one of these types run code of the program's own (a `% Drop` anywhere inside it, a library handle, a closure, a trait object) — and so panic? What a container that releases its entries by hand asks before it records the release (§7.2); F for a `String`, a `Vec` of them, plain data. In the standard library and in an `unsafe` function, a statement `? ( mem_drop_runs_code [T] ) { … } { … }` compiles only the arm the constant selects, as for every type predicate (`mem_cyclic`, `mem_rc_nested`, `mem_resource`): the other arm instantiates nothing (spec §8.5) |
| `( mem_release_rest again )` | runs the closure `again` — a container's restartable release, each entry leaving the container before its destructor runs — until it returns, catching a later destructor's panic and going on, on one frame: the drop of the record a release in progress keeps in the journal (§7.2; stdlib/core/mem.nu, `unsafe`) |
| `( mem_replace [T] place x )` | `x` goes into `place` (a mutable binding, a field of one, or a field through a pointer) and what `place` held comes back, owned; nothing is dropped or copied (stdlib/core/mem.nu, `unsafe`) |
| `( vec_retain [A] v keep )` | the elements `keep` answers T for stay, in order; the rest are dropped, in place, once every element has been judged (in no order of their own); a `keep` or a destructor that panics leaves `v` holding each of its elements once (§7.2) (stdlib/core/vec.nu) |
| `( vec_put_back [A] v i x )` | `x`, read out of slot `i` and updated, goes back: the check-in of a table that lends its records by value; a function handing its parameter on to it writes it back too, for its own callers. Nothing checks that `i` is the slot `x` was read from, so it is `unsafe` only, as `mem_put_back` is (h248) |

**Foreign results a caller owns.** A C function returning a string it
allocated declares its result `→ sink s` (spec §7.2): the binding the
result lands in owns it, so nothing frees it by hand.

**Raw memory that releases itself.** A `RawBlock`
(`( raw_block n )`, stdlib/core/mem.nu) is `n` bytes from the C
allocator, released when the block is dropped; code works through a
typed pointer into it (`# *f ( raw_block_ptr xb )`) and frees nothing by
hand. Moved into a struct, it goes with the struct. The pointer is
malloc's own result, so a loop over several blocks keeps the alias facts
a `Vec`'s data pointer, read back from its control block, does not carry.

**Containers drop their elements.** `vec_free` and `vec_clear` drop the
elements, and `vec_append` moves them from one `Vec` to another
(`vec_extend` copies bits, for elements that own nothing).

**Library handles.** A generic struct `S` whose module defines
`S_drop [..] sink ( S .. ) x` is a library handle. Defining `S_clone` (an
owner of copied contents) or `S_share` (another owner of the same value)
makes it copyable. Every instance is owned, dropped and copied like a
`Vec`, and the module keeps its layout private. `HashMap`, `Set`,
`Deque`, `BTree`, `Box`, `Rc`, `Arc` and `Channel` are library handles. A
non-generic struct with `S_drop sink S x` is one too: `Mutex`, `Cond`
and `Semaphore` are each one reference-counted object, and every copy is
the same lock. A program's own `% Drop` impl for an instance wins over
the library's.

A drop hook is its receiver's destructor, as a `% Drop` impl is: the
receiver is never dropped again on the way out of the hook (that would
run the hook again), and its fields are, once the hook returns — so a
hook that only observes the value (logging, counting) needs nothing more,
and one over a counted block gives its receiver up with `mem_forget` in an
`unsafe` hook. A program's own handle whose hook is `unsafe` is sealed:
its literals and field writes are raw memory too (§6.4).

The standard library's own handles hold their state in a
`( Shared T )` (stdlib/core/rcbox.nu): a counted block whose generic hooks
release it, so no handle hook releases anything itself
(`@ Regex_drop sink Regex r → v {}`), and the share hook's
`shared_clone [T]` names the state for the cycle rules (§7.7). Making
one is raw (the standard library's, or `unsafe` code's); a zero handle is
`# Regex # s 0`.

A program's own handle — one state that every copy shares — wraps a
shared handle of the standard library, and every hook and accessor is safe
code. Which one is decided by what the state does:

| The state | Its handle holds | Read | Changed |
|---|---|---|---|
| built once, then only read (an index, a model, a dataset) | `( Arc Impl )` | `arc_get` lends it | never: build it whole, then `arc_new` |
| changed, one thread (a builder, a cursor, a parser's state) | `( Rc Impl )` | `rc_get` lends it | `rc_take` … `rc_restore` |
| changed, shared between threads (a cache, a connection pool) | `( Locked Impl )` | `locked_get` copies it | `locked_take` … `locked_restore` |
| read on every request, changed rarely (keys, a policy) | `( Locked ( Arc Impl ) )` | `locked_get` shares the snapshot | take it, `arc_new` a changed copy, restore |

<!-- doctest-prelude
$ `stdlib/std/rc.nu`
: CacheImpl { i hits }
@ __cache_put inout CacheImpl c s key s val → v { = . c hits + . c hits 1 }
-->
```nurl
: Cache { ( Rc CacheImpl ) a }
@ Cache_share Cache h → Cache { ^ @ Cache { ( rc_clone [CacheImpl] . h a ) } }
@ Cache_drop sink Cache h → v {}
@ cache_new → Cache { ^ @ Cache { ( rc_new [CacheImpl] @ CacheImpl { 0 } ) } }

@ cache_hits Cache h → i { ^ . ( rc_get [CacheImpl] . h a ) hits }

@ cache_put Cache h s key s val → v {
    : ~ CacheImpl c ( rc_take [CacheImpl] . h a )   // the state, checked out
    ( __cache_put c key val )                        // helpers take `inout CacheImpl`
    ( rc_restore [CacheImpl] . h a c )               // …and checked back in
}
```

The empty hook makes `Cache` a handle; its field is dropped once the hook
returns, and the last owner releases the state. A check-out moves the
state into a local — nothing is copied — and every operation on the value
through any copy of the handle panics (`Rc`) or waits (`Locked`) until it
is restored; one never restored (its owner panicked) leaves the handle
empty, and nothing leaks. A helper that changes the state takes it
`inout`, so a public function checks it out once and the helpers it calls
work on the local. Reaching into the state through a pointer (`arc_ptr`,
`rc_ptr`) is `unsafe`, and changing an `Arc`'s payload that way is a data
race once the handle crosses a thread; the counted blocks of
`stdlib/core/rcbox.nu` are the standard library's own.

**Raw memory reached from an `unsafe` structure.** A struct behind a
`nurl_alloc` pointer is not dropped by the compiler. A parameter stored
there only is a view, never dropped by the callee. A field of an owned
local stored there is copied. A parameter's field stored there is taken
over from the caller.

**A field written through a pointer is replaced.** `= . p f v`, `p` a
`*S`, drops what `f` held, as every other `=` drops what it overwrites:
an `unsafe` setter over a handle's state is the store alone.

<!-- doctest-prelude
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/rcbox.nu`
: MetaImpl { ( Vec String ) feats }
: Meta { ( Shared MetaImpl ) ctl }
@ Meta_drop sink Meta h → v {}
unsafe @ _Meta_ptr Meta h → *MetaImpl { ^ ( shared_ptr [MetaImpl] . h ctl ) }
-->
```nurl
unsafe @ meta_set_feats Meta h ( Vec String ) feats → v {
    : *MetaImpl m ( _Meta_ptr h )
    = . m feats feats              // the old list is dropped here
}
```

The memory must hold a value of the field's type, and the compiler sees
to the three ways it might not:

- **Fresh memory is filled, not replaced.** Through a pointer bound to an
  allocation in the same function (`nurl_alloc`, `nurl_malloc`,
  `nurl_zalloc`, `malloc`, `calloc`, `alloc`, `zalloc`, through a cast
  too) a field store drops nothing.
- **Memory handed out for a struct that owns something is zeroed** when
  the allocation is cast to a pointer to it (`# *S ( nurl_alloc Z S )`),
  and a zero value drops as nothing: a helper that fills the struct
  through a parameter replaces zeros. (`nurl_zalloc` / `arc_zero` memory
  is zero already.)
- **A value claimed out of a place leaves a zero behind.** `: T x . p f`
  then `( mem_take x )` empties `p f`, as handing `. p f` to a consumer
  (`( vec_free [u] . p buf )`) does: a later store there replaces nothing
  `x` owns.

A value written back into the slot it was read from (`mem_put_back`, or
`: item . p k … = . p k item`) replaces nothing either: the slot still
holds it. An **element** written through a pointer (`= . p i v`) is a slot
of memory a container manages, past whose length nothing lives: what it
held is not dropped — `vec_push` writes there, and `vec_set` claims the
old element (`mem_take`) before writing the new one.

**SIMD.** A function taking or returning a SIMD vector by value is always
inlined, so callers and callees agree on how the vector is passed.

### 7.7 Reference-count cycles

Reference counting releases a value when its last handle goes, except a
value that holds, through its own contents, a handle to itself: a graph
node listing its neighbours, a parent and child pointing at each other, a
callback stored in the value it captured. NURL collects such cycles.

**Only types that can close a cycle pay.** The compiler walks a payload
type's ownership graph (fields, Option and enum payloads, `Vec` elements,
library handle contents, closure captures) to the `Rc` handles it can
hold. `Rc T` is *cyclic* when that graph leads from `T` back to `T`, or to
a closure. `( mem_cyclic [T] )` answers it as a constant. Every other
instance (`Rc String`, `Rc Config`, a tree whose nodes hold no `Rc` back)
compiles to plain counting.

**The collector** is synchronous trial deletion (Bacon and Rajan) in the
runtime. A cyclic block is `[ strong ][ weak ][ cc ][ value ]`. A handle
that goes without taking the count to zero files its block as a possible
root. When enough roots accumulate, on `( rc_collect )`, and when the
owning context ends (the thread, the fiber, the program), trial deletion
finds the blocks held only by each other, drops their values and frees
them. The compiler generates a trace function for each cyclic type, and a
closure environment's descriptor traces the handles the environment owns.
`Rc` is not `Send`, so every block belongs to one thread or fiber, and
collection takes no lock. A collection does not start inside a release (a
value being dropped by the runtime, a container's elements): it runs
where that release ends.

**Destructors of collected garbage.** The collector releases garbage the
way reference counting would have, had the cycles not been there. Before
it drops anything, the counts are the handles again and the collector
holds every garbage block itself until the last value is dropped: nothing
is freed under a destructor, whatever it releases, clones or stores. Then
each value is dropped, once:

- **A value that is in no cycle is dropped after every value that holds a
  handle on it.** Its destructor finds what its value holds still whole,
  as it does in an ordinary drop: a list hanging off a cycle goes head
  first.
- **A cycle has no such order.** The collector takes its members' values
  one after the other, as a program breaking the cycle by hand would with
  `rc_take`, and a block whose value it took is empty for good. A
  destructor that reads a member of its own cycle that was taken before
  it (`rc_get`, `rc_set`, `rc_replace`, `rc_take`) panics with `rc: the
  value was released by the cycle collector`. It never reads a dropped
  value. Which member goes first is not specified, so a destructor of a
  type that can sit in a cycle should work on what its own value owns, and
  reach another member only through a `Weak`: `weak_upgrade` answers `F`
  for a member already dropped.
- **A handle a destructor keeps** (stored in a registry that outlives the
  collection) keeps the block, not the value. The block is empty, every
  access through the handle panics as above, and it is freed when the
  handle goes. `rc_restore` is refused on a block of collected garbage.
- **A destructor that panics** is a panic in a drop like any other
  (§7.6). Inside a `recover` extent the rest of the garbage is still
  released, each remaining destructor run once, the first panic is the
  one `recover` reports, and the collector works afterwards. Outside one
  the panic ends the process, at the end of a thread, a fiber or the
  program too.

A cycle of types whose drop runs no code of the program's (no `% Drop`,
no closure) is released in the order it was found. Nobody can tell, and
it pays nothing for the ordering.

**Memory waits, resources do not.** A value whose last handle goes is
dropped immediately, cyclic type or not. Only a value already caught in
an unreachable cycle waits for a collection. That is invisible for
memory, but not for a file or a socket, so:

- A type whose drop is externally observable carries `% Resource`
  (`stdlib/core/marker.nu`): `File`, `BufReader`, `UdpSocket`, `TlsConn`,
  `HttpConn`, `QuicClient`, `ProcChild`, `Database`, `Statement`. Anything
  that owns one is one by structure, and `( mem_resource [T] )` answers it
  as a constant. Releasing memory, a lock or a count is not observable:
  `Mutex` is not a resource. Mark a type of your own when its drop does
  something the outside world sees.
- A cyclic `Rc` of a resource type is collected the moment it may have
  become garbage: a handle that goes without taking the count to zero runs
  trial deletion from that block at once, so the cycle's files close where
  the last outside handle went. Inside a container's release this waits
  until the release finishes, so dropping a `Vec` of handles into one
  graph is a single pass.
- Tearing such a structure down is linear. Rewiring a large *live*
  resource-capable graph is not: every replaced edge that leaves a count
  above zero walks the graph to find it still alive. Keep a large mutable
  graph's OS handles outside it (a table the nodes refer to by index) so
  the graph's type is not resource-capable.
- A resource hidden from the type (behind a `dyn`, inside closure
  captures) is released by the collector. When opening a file or socket
  fails for lack of descriptors (EMFILE / ENFILE), the current context's
  unreachable cycles are collected and the open is retried once.

**Long chains** are released without recursion: a release nests at most
64 deep and queues the rest, so dropping the head of a million-node list
does not overflow the stack.

**Weak handles.** `rc_downgrade` / `weak_upgrade` give a non-owning
handle for a back-edge. The value is dropped when the strong count reaches
zero, and the block is freed when no `Weak` is left either. The strong
handles hold one unit of the weak count together and give it up after the
value is dropped, so a `Weak` the value itself holds on its own block (a
child's pointer to its parent, kept in the parent's subtree) is released
with the block still allocated. Inside that drop, and once the collector
has dropped a value, `weak_upgrade` answers `F`.

**Thread-shared handles cannot form cycles.** `Arc`, `Channel`,
`DChannel` and the library handles over a counted block cross threads,
and a collector for them would have to stop every thread at a safe point.
Their cycles are rejected at compile time instead:

- **An `Arc` whose payload can lead back to it is frozen once made.**
  `( mem_ts_cyclic [( Arc T )] )` walks the thread-shared graph. Every
  `Arc`'s payload is frozen in safe code (§6.5): what `arc_get` lends is
  a view no call may change, so nothing stored through it can close a
  cycle. For such an `Arc`, `arc_set` / `arc_ptr` are compile errors even
  in `unsafe` code. The payload is built first and shared whole, a tree
  from its leaves up. A trait object reads as any other payload: a
  `( Arc %Job )` lends its object, and a method called on it runs on the
  shared box (the trait declares `: Send Sync` for that to cross a
  thread). `ArcWeak` (`arc_downgrade` / `arc_weak_upgrade`)
  points back without owning. A closure inside a library handle's state
  (a job handler, a route) is not followed by this walk: it reached that
  state through a call handed the handle, which the store rule below
  checked, so a cycle through it would pass through the handle and was
  refused there.
- **A store into an existing thread-shared handle may not lead back to
  it.** A call that keeps a value and is handed an existing thread-shared
  handle (`chan_send ch v`, `job_register node … f`,
  `supervisor_add sup … start`) is checked: if the value, or a closure's
  captures, can reach that handle, it is a compile error. A handle value
  stored there is judged by its type, so a structure of shared handles is
  built from its leaves up or points back with a weak reference. A closure
  whose captures cannot be followed is rejected rather than guessed at.
  A trait object is not such a closure: it holds a value of one of the
  types implementing its trait, every one known once the program's impls
  are registered, so it is judged by what those types hold, as an enum by
  its variants. A value holding one, out of a `Vec` element or a join, is
  stored or sent across threads when no impl can hold a closure or a
  handle leading back; a trait no type implements has no object and holds
  nothing.

A cycle through raw memory (a hand-written `*T`, `rc_ptr` stores,
`mem_forget`) is invisible, as raw memory always is (§7.4), and exists
only in `unsafe` code.

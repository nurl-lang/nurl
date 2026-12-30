// stdlib/std/fiber_local.nu — a value that belongs to the running fiber or
// thread.
//
// A server handles a thousand requests at once, and code five calls down
// wants to know which one it is working for: the trace it belongs to, the
// user, the deadline. A global holds one value for the whole program; a
// parameter has to pass through every function on the way. A `FiberLocal` is
// one name with a value per context — per fiber inside a fiber, per thread
// outside — and a fiber or thread starts with a copy of what its starter
// had, so the value follows the work wherever it goes:
//
//   : ( FiberLocal User ) g_user ( make_user )
//   @ make_user → ( FiberLocal User ) { ^ ( fiber_local_new [User] ) }
//
//   ( fiber_local_with [User] g_user u \ → v { ( handle req ) } )
//   …
//   ?? ( fiber_local_get [User] g_user ) { T u → … F → … }
//
// API:
//
//   ( fiber_local_new   [A] )           → ( FiberLocal A )      a name; make it once, at start
//   ( fiber_local_get   [A] l )         → ?A                    a copy of this context's value
//   ( fiber_local_set   [A] l x )       → ?A                    put x (F: nothing) there; the old value back
//   ( fiber_local_enter [A] l x )       → ( FiberLocalHold A )  x until the hold's scope ends
//   ( fiber_local_with  [A] l x body )  → v                     x while body runs
//
// `fiber_local_enter` and `fiber_local_with` put the value back that was there before
// on every way out, a panic included. A hold stays in the context that made
// it (`% NotSend`).
//
// Two contexts never share a value: what a new one starts with is a copy,
// made as `mem_dup` makes one (a handle inside it is the same handle), and
// what either sets later the other does not see. So there is no lock, and a
// read costs a call and four loads. A context that ends drops its values, the
// main one when the program exits. A program may make 64 FiberLocals; a
// FiberLocal is a name, copied freely and never given back.
//
// Copying a value may run code of the program's own, a handle's `S_clone`.
// The value is out of its FiberLocal meanwhile: that code finds none there,
// and one it sets stays.

$ `stdlib/core/mem.nu`

// The runtime keeps the values (runtime_context.c): the place of a key's
// value in the running context, null while it has none (`at`), or made
// (`place`), and a key whose value has left it (`unset`).
& `c` @ nurl_local_key i size *u copy *u drop → i

& `c` @ nurl_local_at i key → *u

& `c` @ nurl_local_place i key → *u

& `c` @ nurl_local_unset i key → v

// The runtime's number for the name, in a pointer's place: only this file
// makes one, so a name's values are always of its type.
: FiberLocal [A] { * A key }

// A context's value goes to what it starts as a copy, which another thread
// may run: a value that must stay on its thread, or one whose copies are one
// state with no lock, is refused.
@ fiber_local_new [A : Send : Sync] → ( FiberLocal A ) {
    : ( @ v i * A ) copy \ i key * A to → v {
        ?? ( fiber_local_get [A] @ ( FiberLocal A ) { # *A key } ) {
            T x → { = . to 0 x }
            F → {}
        }
    }
    : ( @ v * A ) drop \ * A at → v {
        : A x . at 0
        ( mem_take x )
    }
    ^ @ ( FiberLocal A ) { # *A ( nurl_local_key Z A # *u copy 0 # *u drop 0 ) }
}

& `c` @ nurl_atomic_i64_load sync *u p → i

& `c` @ nurl_atomic_i64_store sync *u p i x → v

& `c` @ nurl_atomic_i64_cas sync *u p i expect i desired → i

& `c` @ nurl_sleep_blocking_ms i ms → i

// The FiberLocal of a module that many programs have and few need: made as it
// is first wanted, and nothing as the program starts. `word`: a global of the
// module's own, 0 at first, then its key plus one. (Keys are few and never
// given back, so one thread makes it, -1 there meanwhile, and others wait.)
// SAFETY: requires that `word` is such a global, and that every call with it
// names the same A: the key found there is taken for one of an A.
raw @ fiber_local_once [A : Send : Sync] * u word → ( FiberLocal A ) {
    ~ T {
        : i there ( nurl_atomic_i64_load word )
        ? > there 0 { ^ @ ( FiberLocal A ) { # *A - there 1 } } {}
        ? && == there 0 == 0 ( nurl_atomic_i64_cas word 0 -1 ) {
            : FiberLocalMaking _m @ FiberLocalMaking { word }
            : ( FiberLocal A ) made ( fiber_local_new [A] )
            ( nurl_atomic_i64_store word + # i . made key 1 )
            ^ made
        } {}
        : i _s ( nurl_sleep_blocking_ms 0 )
    }
}

// (No key to be had is a panic: whoever comes next finds out for itself.)
raw : FiberLocalMaking { * u word }

// SAFETY: only fiber_local_once makes one, of the word it was handed.
unsafe @ FiberLocalMaking_drop sink FiberLocalMaking m → v { : i _w ( nurl_atomic_i64_cas . m word -1 0 ) }

// Where this context's value stands, null while it has none: good until
// anything sets a FiberLocal here. For library code that reads a part of a
// value, or copies one whose copy hook is no program's.
// SAFETY: it reads nothing: what comes back is an address, which only unsafe
// code can follow. The key is one fiber_local_new had of the runtime.
unsafe @ fiber_local_at [A] ( FiberLocal A ) l → *A { ^ # *A ( nurl_local_at # i . l key ) }

// A value out of its FiberLocal while it is copied; it goes back when this is
// dropped, after a panic too, unless another stands there by then.
: FiberLocalLent [A] { ( FiberLocal A ) l ? A v }

@ FiberLocalLent_drop [A] sink ( FiberLocalLent A ) o → v {
    ? != 0 # i ( fiber_local_at [A] . o l ) { ^ } {}
    : ?A _none ( fiber_local_set [A] . o l . o v )
}

@ fiber_local_get [A] ( FiberLocal A ) l → ?A {
    : *A p ( fiber_local_at [A] l )
    ? == 0 # i p { ^ @ ?A { F } } {}
    ? ( mem_drop_runs_code [A] ) {
        : ( FiberLocalLent A ) o @ ( FiberLocalLent A ) { l ( fiber_local_set [A] l @ ?A { F } ) }
        ^ ?? . o v { T x → @ ?A { T ( mem_dup x ) } F → @ ?A { F } }
    } {
        ^ @ ?A { T ( mem_dup . p 0 ) }
    }
}

@ fiber_local_set [A] ( FiberLocal A ) l sink ? A x → ?A {
    : *A was ( fiber_local_at [A] l )
    : ~ ? A old @ ?A { F }
    ? != 0 # i was {
        : A v . was 0
        ( mem_take v )
        = old @ ?A { T v }
    } {}
    ?? x {
        T v → {
            : *A p # *A ( nurl_local_place # i . l key )
            = . p 0 v
        }
        F → { ( nurl_local_unset # i . l key ) }
    }
    ^ old
}

// This context's value until the hold is dropped, and the one to put back.
: FiberLocalHold [A] { ( FiberLocal A ) l ? A old }

% NotSend FiberLocalHold {}

@ FiberLocalHold_drop [A] sink ( FiberLocalHold A ) h → v {
    : ?A _was ( fiber_local_set [A] . h l . h old )
}

@ fiber_local_enter [A] ( FiberLocal A ) l sink A x → ( FiberLocalHold A ) {
    ^ @ ( FiberLocalHold A ) { l ( fiber_local_set [A] l @ ?A { T x } ) }
}

@ fiber_local_with [A] ( FiberLocal A ) l sink A x ( @ v ) body → v {
    : ( FiberLocalHold A ) _h ( fiber_local_enter [A] l x )
    ( body )
}

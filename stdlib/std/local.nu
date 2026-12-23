// stdlib/std/local.nu — a value that belongs to the running fiber or thread.
//
// A server handles a thousand requests at once, and code five calls down
// wants to know which one it is working for: the trace it belongs to, the
// user, the deadline. A global holds one value for the whole program; a
// parameter has to pass through every function on the way. A `Local` is
// one name with a value per context — per fiber inside a fiber, per thread
// outside — and a fiber or thread starts with a copy of what its starter
// had, so the value follows the work wherever it goes:
//
//   : ( Local User ) g_user ( make_user )
//   @ make_user → ( Local User ) { ^ ( local_new [User] ) }
//
//   ( local_with [User] g_user u \ → v { ( handle req ) } )
//   …
//   ?? ( local_get [User] g_user ) { T u → … F → … }
//
// API:
//
//   ( local_new   [A] )               → ( Local A )       a name; make it once, at start
//   ( local_get   [A] l )             → ?A                a copy of this context's value
//   ( local_set   [A] l x )           → ?A                put x (F: nothing) there; the old value back
//   ( local_enter [A] l x )           → ( LocalHold A )   x until the hold's scope ends
//   ( local_with  [A] l x body )      → v                 x while body runs
//
// `local_enter` and `local_with` put the value back that was there before
// on every way out, a panic included. A hold stays in the context that made
// it (`% NotSend`).
//
// Two contexts never share a value: what a new one starts with is a copy,
// made as `mem_dup` makes one (a handle inside it is the same handle), and
// what either sets later the other does not see. So there is no lock, and a
// read costs a call and four loads. A context that ends drops its values. A
// program may make 64 Locals; a Local is a name, copied freely and never
// given back.
//
// Copying a value may run code of the program's own, a handle's `S_clone`.
// The value is out of its Local meanwhile: that code finds none there, and
// one it sets stays.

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
: Local [A] { * A key }

// A context's value goes to what it starts as a copy, which another thread
// may run: a value that must stay on its thread, or one whose copies are one
// state with no lock, is refused.
@ local_new [A : Send : Sync] → ( Local A ) {
    : ( @ v i * A ) copy \ i key * A to → v {
        ?? ( local_get [A] @ ( Local A ) { # *A key } ) {
            T x → { = . to 0 x }
            F → {}
        }
    }
    : ( @ v * A ) drop \ * A at → v {
        : A x . at 0
        ( mem_take x )
    }
    ^ @ ( Local A ) { # *A ( nurl_local_key Z A # *u copy 0 # *u drop 0 ) }
}

// Where this context's value stands, null while it has none: good until
// anything sets a Local here. For library code that reads a part of a
// value, or copies one whose copy hook is no program's.
unsafe @ local_at [A] ( Local A ) l → *A { ^ # *A ( nurl_local_at # i . l key ) }

// A value out of its Local while it is copied; it goes back when this is
// dropped, after a panic too, unless another stands there by then.
: LocalLent [A] { ( Local A ) l ? A v }

@ LocalLent_drop [A] sink ( LocalLent A ) o → v {
    ? != 0 # i ( local_at [A] . o l ) { ^ } {}
    : ?A _none ( local_set [A] . o l . o v )
}

@ local_get [A] ( Local A ) l → ?A {
    : *A p ( local_at [A] l )
    ? == 0 # i p { ^ @ ?A { F } } {}
    ? ( mem_drop_runs_code [A] ) {
        : ( LocalLent A ) o @ ( LocalLent A ) { l ( local_set [A] l @ ?A { F } ) }
        ^ ?? . o v { T x → @ ?A { T ( mem_dup x ) } F → @ ?A { F } }
    } {
        ^ @ ?A { T ( mem_dup . p 0 ) }
    }
}

@ local_set [A] ( Local A ) l sink ? A x → ?A {
    : *A was ( local_at [A] l )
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
: LocalHold [A] { ( Local A ) l ? A old }

% NotSend LocalHold {}

@ LocalHold_drop [A] sink ( LocalHold A ) h → v {
    : ?A _was ( local_set [A] . h l . h old )
}

@ local_enter [A] ( Local A ) l sink A x → ( LocalHold A ) {
    ^ @ ( LocalHold A ) { l ( local_set [A] l @ ?A { T x } ) }
}

@ local_with [A] ( Local A ) l sink A x ( @ v ) body → v {
    : ( LocalHold A ) _h ( local_enter [A] l x )
    ( body )
}

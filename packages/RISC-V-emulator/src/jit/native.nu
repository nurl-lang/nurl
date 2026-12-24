// src/jit/native.nu — where generated code meets the machine's raw memory.
//
// The executable pages, and the raw side of filling and patching them, are
// the package x64's (arena.nu). What is vouched for here is what generated
// code is let loose on: a guest's memory with guard areas on both sides, and
// a hart block. Every address code forms stays between the guards (facts.nu
// has the bounds), every other access is to a fixed word of the hart block,
// and its stack is the runtime's own (store.nu says why it is deep enough).

$ `deps/x64/src/arena.nu`
$ `../raw.nu`

// An arena for code that works on this guest's memory; a fault there leads
// to the stub at offset `fault_stub`.
unsafe @ guest_arena i size Win guest i fault_stub → Arena {
    ^ ( arena_new size ( win_reservation guest ) ( win_reserved guest ) fault_stub )
}

// The same for code that works on views of a machine's memory.
unsafe @ view_arena i size Views views i fault_stub → Arena {
    ^ ( arena_new size ( views_reservation views ) ( views_reserved views ) fault_stub )
}

// Run the code at offset `at`, through the arena's `enter`, on a hart.
unsafe @ guest_run Arena a i enter Hart h i at → v { ( arena_run a enter # *u . h p at ) }

// src/jit/native.nu — where generated code meets the machine's raw memory.
//
// The executable pages, and the raw side of filling and patching them, are
// the package x64's (arena.nu). What is vouched for here is what generated
// code is let loose on: a guest's memory with guard areas on both sides, or
// views of it, and a hart block. Every address code forms stays between the
// guards (facts.nu has the bounds), every other access is to a fixed word of
// the hart block, and its stack is the runtime's own (store.nu says why it is
// deep enough). jit.nu runs it (__go).

$ `deps/x64/src/arena.nu`
$ `../machine.nu`

// An arena for code that works on this machine's memory, through `views` of
// it when there are any; a fault there leads to the stub at offset
// `fault_stub`.
// SAFETY: by itself an arena reaches no memory, only the code that __go runs
// in it does. That is the machine's own: it drops its generated code, the
// arena in front of the views, before its memory, and replaces neither.
unsafe @ machine_arena i size Machine m Views views i fault_stub → Arena {
    ? ( views_ok views ) { ^ ( arena_new size ( views_reservation views ) ( views_reserved views ) fault_stub ) } {}
    ^ ( arena_new size ( win_reservation . . m bus win ) ( win_reserved . . m bus win ) fault_stub )
}

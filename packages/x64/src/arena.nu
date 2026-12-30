// packages/x64/src/arena.nu — executable pages for code that is added to and
// patched while other parts of it are in use.
//
// The same memory is mapped twice, once to write and once to run. So no page
// is ever both, and neither adding code nor turning a jump is a system call.
// An arena takes a memory range under its wing, too: a fault that code in
// the arena takes on that memory goes to a stub in the arena, in place of
// ending the process.
//
// Offsets are checked against the arena in every function. What the code
// itself does nobody can check, so the functions that make an arena for some
// memory and that run code are `raw`: an `unsafe` function calls them and
// answers for it.

$ `stdlib/core/vec.nu`

& `c` @ nurl_code_arena i n inout i rx → *u

& `c` @ nurl_code_arena_free *u w i rx i n → v

& `c` @ nurl_guard_code_add_ctx *u code i len *u stub → i

& `c` @ nurl_guard_code_del *u code → v

& `c` @ nurl_guard_mem_add *u base i span → i

& `c` @ nurl_guard_mem_del *u base → v

& `c` @ nurl_call_code2 *u fn *u a *u b → i

// w and rx are the two views of the same `size` bytes; `mem` the memory
// whose faults come back, 0 while there is none
raw : Arena { * u w i rx i size i mem }

% Drop Arena {
    // SAFETY: the fields are what arena_new made, once; an arena without pages
    // has none of it. That no code of it runs any more is arena_run's caller's
    // word.
    unsafe @ drop Arena self → v {
        ? == # i . self w 0 { ^ v } {}
        ( nurl_guard_code_del # *u . self rx )
        ? != . self mem 0 { ( nurl_guard_mem_del # *u . self mem ) } {}
        ( nurl_code_arena_free . self w . self rx . self size )
    }
}

// An arena of `size` bytes that has taken no code yet, for code that works
// on the reservation [base, base + span). A fault there leads to the arena's
// offset `fault_stub`, with three words pushed on the stack of the code: 1
// for a write, the address, and the instruction's address on top. The
// reservation has to outlive the arena. `arena_ok` says whether the host
// gave one: it takes Linux on x86-64, and a stub inside the arena.
// SAFETY: `size` bytes are mapped twice, or nothing is kept: every way out
// undoes what was done before it.
raw @ arena_new i size * u base i span i fault_stub → Arena {
    : ~ i rx 0
    : *u w ? & >= fault_stub 0 < fault_stub size ( nurl_code_arena size rx ) # *u 0
    ? == # i w 0 { ^ @ Arena { # *u 0 0 0 0 } } {}
    ? | == # i base 0 != ( nurl_guard_mem_add base span ) 0 {
        ( nurl_code_arena_free w rx size )
        ^ @ Arena { # *u 0 0 0 0 }
    } {}
    ? != ( nurl_guard_code_add_ctx # *u rx size # *u + rx fault_stub ) 0 {
        ( nurl_guard_mem_del base )
        ( nurl_code_arena_free w rx size )
        ^ @ Arena { # *u 0 0 0 0 }
    } {}
    ^ @ Arena { w rx size # i base }
}

@ arena_ok Arena a → b { ^ > . a size 0 }

// the address the code runs at
@ arena_code Arena a → i { ^ . a rx }

// Copy code to offset `off`; F when it does not fit.
// SAFETY: the range is checked against `size`, which w has.
unsafe @ arena_write Arena a i off ( Vec u ) code → b {
    : i n ( vec_len [u] code )
    ? | < off 0 > off - . a size n { ^ F } {}
    ( nurl_memcpy # s + # i . a w off # s ( vec_data [u] code ) n )
    ^ T
}

// Turn the rel32 at `site` to offset `to`. For code only one thread runs:
// the four bytes are stored one by one.
// SAFETY: the four bytes are checked against `size`.
unsafe @ arena_turn Arena a i site i to → v {
    ? | | | < site 0 > site - . a size 4 < to 0 >= to . a size { ^ v } {}
    : i rel - to + site 4
    : *u q # *u + # i . a w site
    = . q 0 # u & rel 255
    = . q 1 # u & >> rel 8 255
    = . q 2 # u & >> rel 16 255
    = . q 3 # u & >> rel 24 255
}

// Write a jump to offset `to` over what is at `from`: five bytes, or nothing
// when either is outside.
@ arena_lead Arena a i from i to → v {
    ? | | | < from 0 > from - . a size 5 < to 0 >= to . a size { ^ v } {}
    ( __arena_byte a from 233 )
    ( arena_turn a + from 1 to )
}

// SAFETY: the offset is checked against `size`.
unsafe @ __arena_byte Arena a i at i x → v {
    ? | < at 0 >= at . a size { ^ v } {}
    = . . a w at # u & x 255
}

// Call the code at offset `enter` like a C function of two pointers: `arg`,
// and the address of the code at offset `at`.
// The caller's part: there is code at both offsets, whole, that does with `arg`
// and its memory what is right, and the arena lives until it returns.
// SAFETY: both offsets are inside the arena.
raw @ arena_run Arena a i enter * u arg i at → v {
    ? | | | < enter 0 >= enter . a size < at 0 >= at . a size { ^ v } {}
    ( nurl_call_code2 # *u + . a rx enter arg # *u + . a rx at )
}

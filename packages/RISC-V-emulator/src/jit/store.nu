// src/jit/store.nu — what a machine's generated code consists of, as data.

$ `stdlib/core/vec.nu`
$ `../raw.nu`
$ `native.nu`

// where the arena's own code (stubs.nu) starts, as offsets
: Stubs { i enter i leave i fault i dispatch i bottom i miss }

: Jit {
    Arena arena
    Stubs st
    ( Vec i ) w  // the words below
    Cells stack  // return addresses, for generated code to call and return by
    Cells tables  // tables of code addresses, 2048 words each; number 0 is nobody's
    Cells places  // per page of guest addresses, in each view: its table's host address
    Cells pages  // per page of memory: see JP_*
    ( Vec i ) regions  // RG_WORDS words each, by ascending code offset
    ( Vec ( Vec i ) ) side  // per region three: the log, the sites, the entries
    ( Vec i ) nodes  // lists of regions: region, next node
    ( Vec i ) coded  // the places with a table: which, and the memory page it is made from
    // for a system machine (space.nu)
    Views views
    ( Vec i ) shown  // what the views show: SH_*
    Cells by_region  // lists of it, by view and guest address
    Cells by_frame  // and by where in memory it is
}

: i J_USED 0  // bytes of the arena in use
: i J_BASE 1  // … of which the arena's own code
: i J_TABLES 2  // tables given out
: i J_SIDE 3  // words in `side`
: i J_SLICE 4  // instructions the current slice has left
: i J_REGIONS 5  // regions translated since the machine was made
: i J_FLUSHES 6  // how often everything was forgotten
: i J_LEFT 7  // how often generated code returned to the runtime
: i J_HOT 8  // how often a jump leads to an address before it is translated
: i J_VIEW 9  // the view the hart looks through, 0 in user mode
: i J_BIG 10  // 1 when a view shows a part of a page of a gigabyte
: i J_WORDS 11

: i RG_START 0
: i RG_END 1
: i RG_PAGE 2  // the first place it was read from
: i RG_LAST 3  // and the last
: i RG_DEAD 4
: i RG_FAILS 5  // how often something it takes for granted was not so
: i RG_WORDS 6

// A memory page's word: its list of regions (the first node's number and
// one) in bits 0 to 31, and above how often its code changed.
: i JP_DROPS 32

// A page of guest addresses has a place: as many bits of the address as
// Sv39 translates, but for the page's own, and the view's number above them.
: i PLACE_LOG2 27
: i PLACE_MASK 134217727

: i ARENA_SIZE 67108864
: i SIDE_MAX 16777216
: i TABLES_LOG2 23
: i TABLE_LOG2 11

// Generated code runs for at most this many instructions before the runtime
// has a look. Each call it makes is one of them, so the return addresses
// need eight bytes for each; the other half of the stack is the host's, for
// a signal that arrives.
: i SLICE 1048576
: i STACK_LOG2 21

// the host's floating-point control word: every exception masked, none
// raised, to nearest
: i MXCSR_CLEAR 8064

// what J_HOT is unless somebody sets it
: i HOT 24

// A region that takes too much for granted this often is made anew, taking
// nothing.
: i FAILS_MAX 64

// a page whose code has changed this often stays with the interpreter
: i DROPS_MAX 64

@ jit_w Jit j i k → i { ^ ( vec_at [i] . j w k ) }

@ jit_w_set Jit j i k i x → v { ( vec_put [i] . j w k x ) }

@ jit_rg Jit j i r i k → i { ^ ( vec_at [i] . j regions + * r RG_WORDS k ) }

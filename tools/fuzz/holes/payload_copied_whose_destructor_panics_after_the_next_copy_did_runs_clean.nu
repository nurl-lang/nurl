// AGORA-2055. An enum's payload of two words is in a block of its own. Its copy was in the
// panic journal while the next payload's was made; where that one panicked, the thunk that
// releases the copy ran its destructor and then freed the block, so a destructor that panicked
// too left the block to nobody.
// map: §7.2 | B | runs-clean | - | the block of a boxed payload copied already, in the journal while its destructor runs
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: ~ i g_copies 0

// Its copy panics when the count says so.
: Num { i n String s }

@ Num_share Num x → Num {
    = g_copies + g_copies 1
    ? == g_copies 2 { ( panic `no copy` ) } {}
    ^ @ Num { + 100 . x n ( string_clone . x s ) }
}

// …and the release of a copy panics too.
@ Num_drop sink Num x → v { ? > . x n 99 { ( panic `no release` ) } {} }

: | Two { Both Num Num None }

: Box { Two t i k }

@ dup Box d → i {
    : Box e ( mem_dup d )
    ^ . e k
}

@ main → i {
    : Box d @ Box { @ Two { Both @ Num { 1 ( string_from `a` ) } @ Num { 2 ( string_from `b` ) } } 1 }
    ?? ( recover \ → v { : i _ ( dup d ) } ) { T u → ( nurl_println `copied` ) F e → ( nurl_println `stopped` ) }
    ^ 0
}

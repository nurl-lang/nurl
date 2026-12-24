// src/plic.nu — the platform-level interrupt controller.
//
// It gathers the devices' interrupt lines, 1 to 63, and offers them to two
// contexts of the hart: 0 is machine mode, 1 supervisor mode. Lines are
// levels: a source whose line is up is pending until somebody claims it,
// and again after the claim is completed if it is still up.

$ `stdlib/core/vec.nu`
$ `raw.nu`
$ `board.nu`

: i PLIC_BASE 201326592
: i PLIC_SIZE 6291456
: i PLIC_LOG2 7
// sources 1 to PLIC_SOURCES
: i PLIC_SOURCES 63

// the words: 0 to 63 the sources' priorities, then sets of sources
: i PL_LINES 64
: i PL_CLAIMED 65
: i PL_ENABLED 66  // and 67, one per context
: i PL_THRESHOLD 68  // and 69

@ plic_line Cells p i irq b up → v {
    : i bit << 1 & irq 63
    : i set ( cg p PL_LINES )
    ( cs p PL_LINES ? up | set bit & set ~ bit )
}

// the pending source of the highest priority above `least` that the context
// has enabled, the lowest number among equals, 0 for none
@ __best Cells p i context i least → i {
    : ~ i set & & ( cg p PL_LINES ) ~ ( cg p PL_CLAIMED ) ( cg p + PL_ENABLED context )
    ? == set 0 { ^ 0 } {}
    : ~ i best 0
    : ~ i prio least
    : ~ i k 1
    ~ <= k PLIC_SOURCES {
        ? & != 0 & >> set k 1 > ( cg p k ) prio { = best k = prio ( cg p k ) } {}
        = k + k 1
    }
    ^ best
}

@ plic_raises Cells p i context → b { ^ != ( __best p context ( cg p + PL_THRESHOLD context ) ) 0 }

// ── its registers, 32 bits each ─────────────────────────────────

// which half of a set of sources the word at `off` from the set's start is
@ __half i set i off → i { ^ ? == off 0 & set 4294967295 ? == off 4 & >> set 32 4294967295 0 }

@ plic_load Cells p i off i n → i {
    ? != n 4 { ^ 0 } {}
    ? < off 4096 { ^ ? <= off * 4 PLIC_SOURCES ( cg p / off 4 ) 0 } {}
    ? < off 8192 { ^ ( __half & ( cg p PL_LINES ) ~ ( cg p PL_CLAIMED ) - off 4096 ) } {}
    ? & >= off 8192 < off 8448 { ^ ( __half ( cg p + PL_ENABLED / - off 8192 128 ) & off 127 ) } {}
    ? & >= off 2097152 < off 2105344 {
        : i context / - off 2097152 4096
        : i reg & off 4095
        ? == reg 0 { ^ ( cg p + PL_THRESHOLD context ) } {}
        ? == reg 4 {
            // a claim, which the threshold has no say in: the source is this
            // context's until it says it is done
            : i k ( __best p context 0 )
            ? != k 0 { ( cs p PL_CLAIMED | ( cg p PL_CLAIMED ) << 1 k ) } {}
            ^ k
        } {}
    } {}
    ^ 0
}

@ plic_store Cells p i off i n i x → v {
    ? != n 4 { ^ v } {}
    ? < off 4096 { ? & > off 0 <= off * 4 PLIC_SOURCES { ( cs p / off 4 & x 7 ) } {} ^ v } {}
    ? & >= off 8192 < off 8448 {
        : i word + PL_ENABLED / - off 8192 128
        : i at & off 127
        : i old ( cg p word )
        // there is no source 0
        ? == at 0 { ( cs p word | & old -4294967296 & x 4294967294 ) } {}
        ? == at 4 { ( cs p word | & old 4294967295 << & x 4294967295 32 ) } {}
        ^ v
    } {}
    ? & >= off 2097152 < off 2105344 {
        : i context / - off 2097152 4096
        : i reg & off 4095
        ? == reg 0 { ( cs p + PL_THRESHOLD context & x 7 ) } {}
        ? & & == reg 4 & > x 0 <= x PLIC_SOURCES != 0 & >> ( cg p + PL_ENABLED context ) & x 63 1 {
            ( cs p PL_CLAIMED & ( cg p PL_CLAIMED ) ~ << 1 & x 63 )
        } {}
    } {}
}

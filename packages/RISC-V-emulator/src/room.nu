// src/room.nu — where in the address space there is room.
//
// A guest may scatter its pages so that no gap is wide enough and then ask
// for room again and again, or give up all of the address space where nearly
// nothing is mapped. So a word for every 512 pages remembers what is free
// among them. It is worked out when somebody asks and goes when a page of the
// 512 comes or goes; from then on a look at 2 MB is one step.

$ `machine.nu`

: i ROOM_LOG2 9
: i ROOM_PAGES 512

// A word is 0 when all 512 are free, as they are in a new machine, and
// ROOM_ASK when it has to be worked out. Else it has the longest free run in
// bits 0 to 9, the one at the start in 10 to 19, the one at the end in 20 to
// 29, and bit 30 set.
: i ROOM_ASK -1

// Pages [first, first + n), at least one, have been mapped or taken away.
@ room_changed Machine m i first i n → v {
    : ~ i k >> first ROOM_LOG2
    : i last >> - + first n 1 ROOM_LOG2
    ~ <= k last { ( cs . m rooms k ROOM_ASK ) = k + k 1 }
}

// the word of the 512 pages numbered `k`, worked out
@ room_word Machine m i k → i {
    : i known ( cg . m rooms k )
    ? != known ROOM_ASK { ^ known } {}
    : ~ i best 0
    : ~ i head -1
    : ~ i run 0
    : ~ i pg << k ROOM_LOG2
    : i end + pg ROOM_PAGES
    ~ < pg end {
        ? == & ( cg . m pages pg ) PG_MAP 0 { = run + run 1 } {
            ? < head 0 { = head run } {}
            ? > run best { = best run } {}
            = run 0
        }
        = pg + pg 1
    }
    : i word ? < head 0 0 | | | ? > run best run best << head 10 << run 20 << 1 30
    ( cs . m rooms k word )
    ^ word
}

// The highest page p >= low where [p, p + n) is free and ends by `high`; -1
// when there is none.
@ room_find Machine m i low i high i n → i {
    // [pg, end) is free, and what is above has been looked at
    : ~ i end high
    : ~ i pg high
    ~ > pg low {
        : i k - >> pg ROOM_LOG2 1
        : i word ? == & pg - ROOM_PAGES 1 0 ( room_word m k ) ROOM_ASK
        : i tail ? == word 0 ROOM_PAGES & >> word 20 1023
        ? & != word ROOM_ASK & < + - end pg tail n < & word 1023 n {
            // not here: on with the run these pages begin with
            = pg - pg ROOM_PAGES
            ? != word 0 { = end + pg & >> word 10 1023 } {}
            continue
        } {}
        // page by page, up to the edge of the next 512 at most
        = pg - pg 1
        ? != & ( cg . m pages pg ) PG_MAP 0 { = end pg } { ? == - end pg n { ^ pg } {} }
    }
    ^ -1
}

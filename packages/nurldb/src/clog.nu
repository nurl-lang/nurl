// packages/nurldb/src/clog.nu — the commit log: what became of each
// transaction.
//
//   ( clog_new )                        → Clog  no transaction has finished
//   ( clog_at c xid )                   → i     XS_RUNNING, XS_COMMITTED or
//                                               XS_ABORTED; from any thread
//   ( clog_grown c xid )                → Clog  the same log with room for xid
//   ( clog_mark c xid state )           → v     by one thread at a time
//   ( clog_of_bytes b ) ( clog_bytes c n )      the file's form: a byte each
//
// Every version of a row that a scan meets asks for one transaction or two, so
// this is read without a lock: threads that share a scan would spend it on
// handing the lock's cache line to each other. A transaction has two bits, 32
// a word, that are only read and written with atomic instructions. The words are
// in parts that never move: part 0 has the first CLOG_FIRST transactions and
// each part after it as many as all before it, so there are few of them however
// many transactions there were. A log that grows is a new list of the same
// parts and one more. A reader takes the list once (Clog_share, txn.nu's
// txn_clog); what is marked after that in the parts it has it sees, and a
// transaction beyond them is one still running for it.

$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/bytes.nu`

: i XS_RUNNING 0
: i XS_COMMITTED 1
: i XS_ABORTED 2

: i CLOG_FIRST 4096
: i CLOG_WORD 32  // transactions in a word

: Clog { ( Arc ( Vec Atomics ) ) parts }

@ Clog_share Clog c → Clog { ^ @ Clog { ( arc_clone [( Vec Atomics )] . c parts ) } }

@ Clog_drop sink Clog c → v {}

@ clog_new → Clog { ^ @ Clog { ( arc_new [( Vec Atomics )] ( vec_new [Atomics] ) ) } }

@ __clog_part i xid → i { ^ ? < xid CLOG_FIRST 0 - 52 ( nurl_clz xid ) }

// The first transaction of a part.
@ __clog_base i part → i { ^ ? == part 0 0 << CLOG_FIRST - part 1 }

@ clog_at Clog c i xid → i {
    : ( Vec Atomics ) parts ( arc_get [( Vec Atomics )] . c parts )
    : i p ( __clog_part xid )
    ? >= p ( vec_len [Atomics] parts ) { ^ XS_RUNNING } {}
    : i at - xid ( __clog_base p )
    ^ & >> ( atomics_load ( vec_at [Atomics] parts p ) / at CLOG_WORD ) * 2 % at CLOG_WORD 3
}

@ clog_has_room Clog c i xid → b { ^ < ( __clog_part xid ) ( vec_len [Atomics] ( arc_get [( Vec Atomics )] . c parts ) ) }

@ clog_grown Clog c i xid → Clog {
    : ( Vec Atomics ) parts ( vec_new [Atomics] )
    : ( Vec Atomics ) old ( arc_get [( Vec Atomics )] . c parts )
    ~ p old { ( vec_push [Atomics] parts ( Atomics_share p ) ) }
    ~ <= ( vec_len [Atomics] parts ) ( __clog_part xid ) {
        : i p ( vec_len [Atomics] parts )
        ( vec_push [Atomics] parts ( atomics_new / ? == p 0 CLOG_FIRST ( __clog_base p ) CLOG_WORD ) )
    }
    ^ @ Clog { ( arc_new [( Vec Atomics )] parts ) }
}

// (The log has room for `xid`.)
@ clog_mark Clog c i xid i state → v {
    : i p ( __clog_part xid )
    : i at - xid ( __clog_base p )
    : Atomics words ( vec_at [Atomics] ( arc_get [( Vec Atomics )] . c parts ) p )
    : i shift * 2 % at CLOG_WORD
    : i k / at CLOG_WORD
    ( atomics_store words k | & ( atomics_load words k ) ^^ -1 << 3 shift << state shift )
}

// The file has a byte for each transaction. Eight of them are gathered into 16 bits
// of a word, or spread from there, at once: a checkpoint writes the whole log out
// while every statement waits, and it has them all, however old.
@ __clog_gather i bytes → i {
    : i a & bytes 217020518514230019  // 0x03 in each byte
    : i b & | a >> a 6 4222189076152335  // 0x000f…: two states in 4 bits
    : i c & | b >> b 12 1095216660735  // 0x000000ff…: four in 8
    ^ & | c >> c 24 65535
}

@ __clog_spread i states → i {
    : i a & | states << states 24 1095216660735
    : i b & | a << a 12 4222189076152335
    ^ & | b << b 6 217020518514230019
}

@ clog_of_bytes ( Vec u ) b → Clog {
    : i n ( vec_len [u] b )
    ? == n 0 { ^ ( clog_new ) } {}
    : Clog c ( clog_grown ( clog_new ) - n 1 )
    : ( Vec Atomics ) parts ( arc_get [( Vec Atomics )] . c parts )
    : i whole - n % n CLOG_WORD
    : ~ i xid 0
    ~ < xid whole {
        : ~ i word 0
        : ~ i k 0
        ~ < k 4 {
            : i eight ?? ( bytes_read_u64_le b + xid * k 8 ) { T x → # i x F → 0 }
            = word | word << ( __clog_gather eight ) * k 16
            = k + k 1
        }
        : i p ( __clog_part xid )
        ( atomics_store ( vec_at [Atomics] parts p ) / - xid ( __clog_base p ) CLOG_WORD word )
        = xid + xid CLOG_WORD
    }
    ~ < xid n { ( clog_mark c xid # i ( vec_at [u] b xid ) ) = xid + xid 1 }
    ^ c
}

// The fate of the transactions below `n`.
@ clog_bytes Clog c i n → ( Vec u ) {
    : ( Vec u ) out ( vec_with_cap [u] n )
    : ( Vec Atomics ) parts ( arc_get [( Vec Atomics )] . c parts )
    // (Those the log has no part for are none that finished.)
    : i has ( vec_len [Atomics] parts )
    : i end ? == has 0 0 << CLOG_FIRST - has 1
    : i whole - n % n CLOG_WORD
    : ~ i xid 0
    ~ && < xid whole < xid end {
        : i p ( __clog_part xid )
        : i word ( atomics_load ( vec_at [Atomics] parts p ) / - xid ( __clog_base p ) CLOG_WORD )
        : ~ i k 0
        ~ < k 4 { ( bytes_push_u64_le out # u64 ( __clog_spread & >> word * k 16 65535 ) ) = k + k 1 }
        = xid + xid CLOG_WORD
    }
    ~ < xid n { ( vec_push [u] out # u ( clog_at c xid ) ) = xid + xid 1 }
    ^ out
}

// ple.nu — the rows of qwen4exp's PLE table that a sequence's n-grams pick.
//
// The table is larger than the model's weights without it (150 M rows of 136
// bytes: 21 GB) and stays in the file. A position reads a row of it for each
// hash head — 16 of them, anywhere in the table — so its rows are the disk's
// smallest unit each, and what matters is that they are asked for all at
// once and early:
//
//   ( ple_row_ids h toks at n )    → Vec i   which rows positions at … read
//   ( ple_gather gg tab ids rb )   → Vec u   their bytes, as the file has them
//   ( ple_reader … )               → PleReader   a prompt's, read ahead by
//                                    threads of its own, chunk after chunk
//   ( ple_take r at )              → ?Vec u  the chunk at `at`, waited for
//                                    (F: it will not come)
//
//   ( ple_asker gg tab rb )        → PleAsker   a decode step's, read by a
//                                    thread while the step's first layers run
//   ( ple_asker_want a ids )       these rows next: nobody waits
//   ( ple_asker_get a )            → Vec u  the last ones wanted, waited for
//
// Dropped, a reader stops: the chunk its thread is at is the last.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/sysinfo.nu`
$ `stdlib/std/time.nu`
$ `deps/gguf/src/gguf.nu`

// The hash: `ng` − 1 gram sizes (2 … ng tokens) of `hpg` heads each; a
// multiplier a token, and a head's range of the table (off, vs). A token
// `eos` cuts the gram: it and what is before it read as eos.
: PleHash { i ng i hpg i eos ( Vec i ) mul ( Vec i ) off ( Vec i ) vs }

@ ple_hash0 → PleHash { ^ @ PleHash { 0 0 0 ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) } }

// Rows a position reads.
@ ple_heads PleHash h → i { ^ * - . h ng 1 . h hpg }

// The table rows of positions at … at + n − 1 of the tokens `toks` (those
// before them read out of it too, as far as there are any), position by
// position: for each gram size its heads' hashed rows.
@ ple_row_ids PleHash h ( Vec i ) toks i at i n → ( Vec i ) {
    : i ng . h ng
    : i hpg . h hpg
    : i eos . h eos
    : ( Vec i ) out ( vec_with_cap [i] * n ( ple_heads h ) )
    : ~ ( Vec i ) ctx ( vec_zeroed [i] ng )
    : ~ i t 0
    ~ < t n {
        : i pos + at t
        : b _c ( vec_set [i] ctx 0 ( vec_at [i] toks pos ) )
        : ~ b cut F
        : ~ i s 1
        ~ < s ng {
            : i pp - pos s
            : i tk ? | cut < pp 0 -1 ( vec_at [i] toks pp )
            = cut | | cut < tk 0 == tk eos
            : b _d ( vec_set [i] ctx s ? cut eos tk )
            = s + s 1
        }
        : ~ i g 2
        : ~ i mixed * ( vec_at [i] ctx 0 ) ( vec_at [i] . h mul 0 )
        ~ <= g ng {
            = mixed ^^ mixed * ( vec_at [i] ctx - g 1 ) ( vec_at [i] . h mul - g 1 )
            : ~ i k 0
            ~ < k hpg {
                : i hd + * - g 2 hpg k
                ( vec_push [i] out + % mixed ( vec_at [i] . h vs hd ) ( vec_at [i] . h off hd ) )
                = k + k 1
            }
            = g + g 1
        }
        = t + t 1
    }
    ^ out
}

// Rows `ids` of tensor `tab`, `rb` bytes each, one after another. Asked for
// all at once before the first is read: the disk then reads them at its
// queue depth, where a row read unasked is a wait of its own and the
// mapping's read-around (256 KiB for 136 bytes). A row outside the table is
// zeros.
@ ple_gather Gguf gg i tab ( Vec i ) ids i rb → ( Vec u ) {
    : i n ( vec_len [i] ids )
    : ~ ( Vec u ) out ( vec_with_cap [u] + * n rb 4 )
    ?? ( gguf_tensor_at gg tab ) {
        T t → {
            : ( Slice u ) tb ( gguf_tensor_bytes gg t )
            : i nrow / ( slice_len [u] tb ) rb
            : ~ i k 0
            ~ < k n { ( gguf_tensor_willneed gg t * ( vec_at [i] ids k ) rb rb ) = k + k 1 }
            = k 0
            ~ < k n {
                : i r ( vec_at [i] ids k )
                ? & >= r 0 < r nrow { ( bytes_extend_slice out ( slice_window [u] tb * r rb rb ) ) } { : b _z ( vec_resize_zeroed [u] out + ( vec_len [u] out ) rb ) }
                = k + k 1
            }
        }
        F → { : b _z ( vec_resize_zeroed [u] out * n rb ) }
    }
    ^ out
}

// The bytes a reader holds ahead of the one who takes them.
: i PLE_AHEAD 268435456

// Its threads: one asks for some 140 000 rows a second at most, which is less
// than a disk gives (187 000 on the NVMe drive this was measured on, reached by two).
: i PLE_THREADS 4

// Chunks of rows, in order, read by threads that take turns: `next` the position
// the one to come starts at (-1: none will), `at0` the first one's; per thread
// its chunks and `room`, a permit for each it may have ready. `waited`: how long
// whoever takes them stood still, ns.
: PleReader { ( Vec ( Channel ( Vec u ) ) ) ch ( Vec Semaphore ) room i next i at0 i chunk i waited }

@ ple_reader0 → PleReader { ^ @ PleReader { ( vec_new [( Channel ( Vec u ) )] ) ( vec_new [Semaphore] ) -1 0 1 0 } }

% Drop PleReader {
    @ drop PleReader r → v {
        // (their next sends fail; a permit, should one wait for it)
        : ~ i k 0
        ~ < k ( vec_len [( Channel ( Vec u ) )] . r ch ) {
            ?? ( vec_get [( Channel ( Vec u ) )] . r ch k ) { T c → { ( chan_close [( Vec u )] c ) } F → {} }
            ?? ( vec_get [Semaphore] . r room k ) { T s → { ( sem_release s ) } F → {} }
            = k + k 1
        }
    }
}

// The rows of positions at … at + n − 1, `chunk` of them at a time, read by
// threads of its own (none to be had: a reader nothing comes from).
@ ple_reader Gguf gg i tab PleHash h ( Vec i ) toks i at i n i chunk i rb → PleReader {
    : ~ PleReader r ( ple_reader0 )
    : i nc / + n - chunk 1 chunk
    : i cpus / + ( sys_available_parallelism ) 1 2
    : i nt0 ? < cpus PLE_THREADS cpus PLE_THREADS
    : i nt ? < nc nt0 nc nt0
    : i most / PLE_AHEAD * * * chunk ( ple_heads h ) rb ? < nt 1 1 nt
    // (the threads' own: the tokens the range reads, the hash, the file)
    : i lo ? > at . h ng - at . h ng 0
    : ~ i t 0
    ~ < t nt {
        : ( Channel ( Vec u ) ) ch ( chan_new [( Vec u )] )
        : ( Channel ( Vec u ) ) out ( Channel_share [( Vec u )] ch )
        : Semaphore room ( sem_new ? > most 1 most 1 )
        : Semaphore has ( Semaphore_share room )
        : ( Vec i ) tk ( vec_with_cap [i] - + at n lo )
        ( vec_extend_range [i] tk toks lo - + at n lo )
        : PleHash hh ( mem_dup h )
        : Gguf g ( Gguf_share gg )
        : i first * t chunk
        : i step * nt chunk
        : ( @ v ) body \ → v {
            : ~ i c first
            : ~ b go T
            ~ & go < c n {
                : i take ? < - n c chunk - n c chunk
                ( sem_acquire has )
                = go & ! ( chan_is_closed [( Vec u )] out ) ( chan_send [( Vec u )] out ( ple_gather g tab ( ple_row_ids hh tk - + at c lo take ) rb ) )
                = c + c step
            }
            ( chan_close [( Vec u )] out )
        }
        ?? ( thread_spawn_owned body ) {
            T th → { ( thread_detach th ) }
            F _ → { ^ ( ple_reader0 ) }
        }
        ( vec_push [( Channel ( Vec u ) )] . r ch ch )
        ( vec_push [Semaphore] . r room room )
        = t + t 1
    }
    ? > nt 0 { = . r next at = . r at0 at = . r chunk chunk } {}
    ^ r
}

// The chunk of rows that starts at position `at`, waited for; those before
// it are let go. F: it does not come from here.
@ ple_take inout PleReader r i at → ?( Vec u ) {
    : i t0 ( monotonic_ns )
    ~ & >= . r next 0 <= . r next at {
        : i was . r next
        : i k % / - was . r at0 . r chunk ( vec_len [( Channel ( Vec u ) )] . r ch )
        : ?( Vec u ) got ?? ( vec_get [( Channel ( Vec u ) )] . r ch k ) { T c → ( chan_recv [( Vec u )] c ) F → @ ?( Vec u ) { F } }
        ?? got {
            T raw → {
                ?? ( vec_get [Semaphore] . r room k ) { T s → { ( sem_release s ) } F → {} }
                = . r next + was . r chunk
                ? == was at {
                    = . r waited + . r waited - ( monotonic_ns ) t0
                    ^ @ ?( Vec u ) { T raw }
                } {}
            }
            F → { = . r next -1 }
        }
    }
    ^ @ ?( Vec u ) { F }
}

// A thread that gathers the rows it is asked for. Sixteen rows take some
// 400 µs, most of it the disk's: who knows a token's rows before the kernels
// need them asks at once. `ids` the last ones asked for, `due` the answers
// still to come, theirs the last.
: PleAsker { ( Channel ( Vec i ) ) ask ( Channel ( Vec u ) ) got ( Vec i ) ids i due b on }

@ ple_asker0 → PleAsker { ^ @ PleAsker { ( chan_new [( Vec i )] ) ( chan_new [( Vec u )] ) ( vec_new [i] ) 0 F } }

% Drop PleAsker {
    @ drop PleAsker a → v { ( chan_close [( Vec i )] . a ask ) }
}

@ ple_asker Gguf gg i tab i rb → PleAsker {
    : ~ PleAsker a ( ple_asker0 )
    : ( Channel ( Vec i ) ) ask ( Channel_share [( Vec i )] . a ask )
    : ( Channel ( Vec u ) ) got ( Channel_share [( Vec u )] . a got )
    : Gguf g ( Gguf_share gg )
    : ( @ v ) body \ → v {
        : ~ b more T
        ~ more {
            ?? ( chan_recv [( Vec i )] ask ) {
                T ids → { = more ( chan_send [( Vec u )] got ( ple_gather g tab ids rb ) ) }
                F → { = more F }
            }
        }
        ( chan_close [( Vec u )] got )
    }
    ?? ( thread_spawn_owned body ) {
        T th → { ( thread_detach th ) = . a on T }
        F _ → {}
    }
    ^ a
}

// Rows `ids` are wanted next (asked for already: nothing to do).
@ ple_asker_want inout PleAsker a ( Vec i ) ids → v {
    ? & > . a due 0 ( vec_eq [i] . a ids ids \ i x i y → b { ^ == x y } ) { ^ } {}
    = . a ids ( vec_clone [i] ids )
    ? ( chan_send [( Vec i )] . a ask ( vec_clone [i] ids ) ) { = . a due + . a due 1 } { = . a on F }
}

// The rows wanted last. F: the thread is gone.
@ ple_asker_get inout PleAsker a → ?( Vec u ) {
    : ~ ? ( Vec u ) r @ ?( Vec u ) { F }
    ~ > . a due 0 {
        = r ( chan_recv [( Vec u )] . a got )
        = . a due - . a due 1
    }
    ^ r
}

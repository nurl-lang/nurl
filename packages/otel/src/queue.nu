// otel/queue.nu — ended records on their way to the exporting thread: bounded,
// and never waited for.
//
// A queue is a few shards, each with a lock of its own, and a thread always
// begins with the same one: two threads that end spans at once hardly ever
// meet, and one that finds a shard taken goes to the next. A shard has a buffer for each instrumentation scope, and a record is
// written straight into it, as one field of the message the exporter sends
// around it. So a buffer is a piece of a request as it lies, and is sent from
// where it is, and beside it stands where each record ends, so that cutting
// one into batches looks at no record. Taking the queue swaps the buffers for
// empty ones: they are used again and again, and nothing is allocated for a
// record. One much larger than what was last in it is not kept.
//
// How much the queue holds is one number for all of it. A shard asks for room
// a few records at a time, and what it did not use goes back when the queue
// is taken. Whoever comes with a record says how large it is, and the room is
// its own before a byte is written.

$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/thread.nu`

// All of it together holds no more than this, whatever the records' size.
: i OTEL_QUEUE_MAX_BYTES 33554432

: i __SHARDS 16

// One scope's records in a shard.
: OtelRun { ( Vec u ) bytes ( Vec i ) ends }

@ __run_new → OtelRun { ^ @ OtelRun { ( vec_new [u] ) ( vec_new [i] ) } }

// The same buffers, empty, or new ones for any four times what it held.
@ __runs_again ( Vec OtelRun ) runs → v {
    : ~ i k 0
    ~ < k ( vec_len [OtelRun] runs ) {
        : OtelRun r ( vec_at [OtelRun] runs k )
        : b oversized || > ( vec_cap [u] . r bytes ) + 4096 * 4 ( vec_len [u] . r bytes )
        > ( vec_cap [i] . r ends ) + 512 * 4 ( vec_len [i] . r ends )
        ? oversized { ( vec_put [OtelRun] runs k ( __run_new ) ) } {
            ( vec_clear [u] . r bytes )
            ( vec_clear [i] . r ends )
        }
        = k + k 1
    }
}

// `credit`: records it may still take. `granted`: what it was given of the
// queue's room since it was last taken.
: OtelShard { ( Vec OtelRun ) by_scope i count i credit i granted b ring b closed }

: OtelQueue {
    ( Vec ( Locked OtelShard ) ) shards
    Atomic granted  // the room given out, in records
    Atomic dropped
    Atomic closing
    i max  // records
    i batch  // ring the bell at this many
    i chunk  // records a shard asks for at a time
    i unit  // bytes a record has for the room it takes
    OtelBell bell
}

// ── a bell ─────────────────────────────────────────────────────────
//
// Wakes a thread that waits for something to change. Whoever waits reads
// `otel_bell_rings` first, then looks at what it waits for, then waits for a
// ring after those: one that comes in between is not missed.

: OtelBell { Mutex m Cond c Atomic rings }

@ otel_bell_new → OtelBell { ^ @ OtelBell { ( mutex_new ) ( cond_new ) ( atomic_new 0 ) } }

@ otel_bell_rings OtelBell b → i { ^ ( atomic_load . b rings ) }

@ otel_bell_ring OtelBell b → v {
    ( mutex_with . b m \ → v {
        : i _n ( atomic_add . b rings 1 )
        ( cond_broadcast . b c )
    } )
}

// Until it has rung more than `heard` times, `ms` milliseconds at most.
@ otel_bell_wait OtelBell b i heard i ms → v {
    ? <= ms 0 { ^ } {}
    ( mutex_with . b m \ → v {
        ? == heard ( atomic_load . b rings ) { : b _rung ( cond_wait_ms . b c . b m ms ) } {}
    } )
}

// ── the queue ──────────────────────────────────────────────────────

@ otel_queue_new i most i batch → OtelQueue {
    // (A record takes room for one at least, and one byte does at least.)
    : i max ? <= most 0 1 ? > most OTEL_QUEUE_MAX_BYTES OTEL_QUEUE_MAX_BYTES most
    : ( Vec ( Locked OtelShard ) ) shards ( vec_with_cap [( Locked OtelShard )] __SHARDS )
    : ~ i k 0
    ~ < k __SHARDS {
        ( vec_push [( Locked OtelShard )] shards ( locked_new [OtelShard] @ OtelShard { ( vec_new [OtelRun] ) 0 0 0 F F } ) )
        = k + k 1
    }
    : i chunk / max * 4 __SHARDS
    : i unit / OTEL_QUEUE_MAX_BYTES max
    ^ @ OtelQueue {
        shards ( atomic_new 0 ) ( atomic_new 0 ) ( atomic_new 0 )
        max
        ? & > batch 0 <= batch max batch max
        ? < chunk 1 1 ? > chunk 32 32 chunk
        unit
        ( otel_bell_new )
    }
}

// Room for `need` records in `s`, while there is some.
@ __queue_grant OtelQueue q inout OtelShard s i need → v {
    ~ < . s credit need {
        : i before ( atomic_add . q granted . q chunk )
        : i left - . q max before
        : i got ? < left 0 0 ? < left . q chunk left . q chunk
        ? < got . q chunk { : i _n ( atomic_add . q granted - got . q chunk ) } {}
        ? == got 0 { ^ } {}
        = . s credit + . s credit got
        = . s granted + . s granted got
        ? & < before . q batch >= + before got . q batch { = . s ring T } {}
    }
}

// A record is put in the queue in two steps: what the first hands back, by
// value, is a shard. The caller writes one protobuf field of at most `size`
// bytes at the end of otel_put_buffer and gives the shard back with
// otel_queue_end at once. F: the queue is full or closed, and the record is
// dropped.
: OtelPut { i shard i scope i from OtelShard s }

@ otel_queue_begin OtelQueue q i scope i size → ?OtelPut {
    // (Threads whose numbers follow each other use shards that do not lie
    // beside each other.)
    : i first & * ( thread_ordinal ) 5 - __SHARDS 1
    : i need + 1 / size . q unit
    ? > need . q max { ^ ( __queue_refuse q ) } {}
    : ~ i k first
    ~ T {
        ?? ( locked_try_take [OtelShard] ( vec_at [( Locked OtelShard )] . q shards k ) ) {
            T taken → { ^ ( __queue_begin_in q k scope need taken ) }
            F → {}
        }
        = k & + k 1 - __SHARDS 1
        // (As many threads as there are shards write at this moment.)
        ? == k first { ^ ( __queue_refuse q ) } {}
    }
}

@ __queue_refuse OtelQueue q → ?OtelPut {
    : i _n ( atomic_add . q dropped 1 )
    ^ @ ?OtelPut { F }
}

@ __queue_begin_in OtelQueue q i k i scope i need sink OtelShard taken → ?OtelPut {
    : ~ OtelShard s taken
    ? && < . s credit need ! . s closed { ( __queue_grant q s need ) } {}
    ? || . s closed < . s credit need {
        // (What there was of room is the shard's until the queue is taken:
        // let that be soon, for the others.)
        : b ring . s ring
        = . s ring F
        ( locked_restore [OtelShard] ( vec_at [( Locked OtelShard )] . q shards k ) s )
        ? ring { ( otel_bell_ring . q bell ) } {}
        ^ ( __queue_refuse q )
    } {}
    = . s credit - . s credit need
    ~ <= ( vec_len [OtelRun] . s by_scope ) scope { ( vec_push [OtelRun] . s by_scope ( __run_new ) ) }
    ^ @ ?OtelPut { T @ OtelPut { k scope ( vec_len [u] . ( vec_at [OtelRun] . s by_scope scope ) bytes ) s } }
}

inline @ otel_put_buffer OtelPut p → ( Vec u ) { ^ . ( vec_at [OtelRun] . . p s by_scope . p scope ) bytes }

@ otel_queue_end OtelQueue q sink OtelPut put → v {
    : i k . put shard
    : OtelRun run ( vec_at [OtelRun] . . put s by_scope . put scope )
    : i end ( vec_len [u] . run bytes )
    ( vec_push [i] . run ends end )
    // The next record goes behind this one, where the exporting thread has
    // been since: what it takes to get that memory back is under way by then.
    ( _vec_prefetch_end [u] . run bytes + - end . put from 64 )
    : ~ OtelShard s . put s
    = . s count + . s count 1
    : b ring . s ring
    = . s ring F
    ( locked_restore [OtelShard] ( vec_at [( Locked OtelShard )] . q shards k ) s )
    ? ring { ( otel_bell_ring . q bell ) } {}
}

// Both steps for one who has a closure to write with.
@ otel_queue_put OtelQueue q i scope i size ( @ v ( Vec u ) ) write → b {
    ^ ?? ( otel_queue_begin q scope size ) {
        T p → { ( write ( otel_put_buffer p ) ) ( otel_queue_end q p ) T }
        F → F
    }
}

// What a queue held: each shard's buffers, by scope.
: OtelTaken { ( Vec ( Vec OtelRun ) ) shards i count }

@ otel_taken_new → OtelTaken {
    : ( Vec ( Vec OtelRun ) ) shards ( vec_with_cap [( Vec OtelRun )] __SHARDS )
    : ~ i k 0
    ~ < k __SHARDS { ( vec_push [( Vec OtelRun )] shards ( vec_new [OtelRun] ) ) = k + k 1 }
    ^ @ OtelTaken { shards 0 }
}

// Everything in the queue, into `t`, whose own buffers, emptied, take their
// place.
@ otel_queue_take OtelQueue q inout OtelTaken t → v {
    : b last != 0 ( atomic_load . q closing )
    = . t count 0
    : ~ i given 0
    : ~ i k 0
    ~ < k __SHARDS {
        : ( Vec OtelRun ) mine ?? ( vec_replace [( Vec OtelRun )] . t shards k ( vec_new [OtelRun] ) ) { T v → v F → ( vec_new [OtelRun] ) }
        ( __runs_again mine )
        : ~ OtelShard s ( locked_take [OtelShard] ( vec_at [( Locked OtelShard )] . q shards k ) )
        ( vec_put [( Vec OtelRun )] . t shards k ( mem_replace [( Vec OtelRun )] . s by_scope mine ) )
        = . t count + . t count . s count
        = given + given . s granted
        = . s count 0
        = . s credit 0
        = . s granted 0
        = . s closed last
        ( locked_restore [OtelShard] ( vec_at [( Locked OtelShard )] . q shards k ) s )
        = k + k 1
    }
    : i _n ( atomic_add . q granted - 0 given )
}

// As many as this are in the queue, or a few fewer: room given out counts.
@ otel_queue_count OtelQueue q → i { ^ ( atomic_load . q granted ) }

// Nothing goes in after what is taken next.
@ otel_queue_close OtelQueue q → v { ( atomic_store . q closing 1 ) }

@ otel_queue_dropped OtelQueue q → i { ^ ( atomic_load . q dropped ) }

@ otel_queue_count_dropped OtelQueue q i n → v { : i _n ( atomic_add . q dropped n ) }

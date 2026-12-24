// queue.nu — the queue between those who record and the one who exports: it
// makes nobody wait, holds no more than it may, and gives memory back.

$ `deps/otel/src/queue.nu`
$ `stdlib/core/string.nu`

@ put OtelQueue q i scope i size → b {
    ^ ( otel_queue_put q scope size \ ( Vec u ) out → v { ( vec_append [u] out ( vec_zeroed [u] size ) ) } )
}

@ held OtelTaken t → i {
    : ~ i n 0
    ~ shard . t shards { ~ run shard { = n + n ( vec_cap [u] . run bytes ) } }
    ^ n
}

@ say s what b yes → v { ( nurl_print what ) ( nurl_println ? yes ` yes` ` no` ) }

@ closed → b {
    : OtelQueue q ( otel_queue_new 100 100 )
    : ~ OtelTaken t ( otel_taken_new )
    ( otel_queue_close q )
    ( otel_queue_take q t )
    ^ ( put q 0 10 )
}

@ main → i {
    : OtelQueue q ( otel_queue_new 100 100 )
    : ~ OtelTaken t ( otel_taken_new )

    // More than all of it may hold is not even begun.
    ( say `40 MB taken:` ( put q 0 40000000 ) )
    ( say `20 MB taken:` ( put q 0 20000000 ) )
    ( say `20 MB more:` ( put q 1 20000000 ) )
    ( say `a small one:` ( put q 1 100 ) )
    ( nurl_println_int ( otel_queue_dropped q ) )

    // What a burst left goes round once more with nothing in it, and is gone.
    ( otel_queue_take q t )
    ( say `the burst is held:` >= ( held t ) 20000000 )
    : ~ i rounds 0
    ~ < rounds 3 { ( otel_queue_take q t ) = rounds + rounds 1 }
    ( say `and given back:` < ( held t ) 100000 )
    ( say `20 MB again:` ( put q 1 20000000 ) )
    ( otel_queue_take q t )

    // Every shard in somebody's hands: a record is dropped, at once.
    : ( Vec OtelShard ) out ( vec_new [OtelShard] )
    ~ shard . q shards { ( vec_push [OtelShard] out ( locked_take [OtelShard] shard ) ) }
    ( say `taken with no shard free:` ( put q 0 10 ) )
    ( locked_restore [OtelShard] ( vec_at [( Locked OtelShard )] . q shards 3 ) ?? ( vec_pop [OtelShard] out ) { T s → s F → @ OtelShard { ( vec_new [OtelRun] ) 0 0 0 F F } } )
    ( say `with one free:` ( put q 0 10 ) )
    ( say `closed:` ( closed ) )
    ^ 0
}

// front_basic.nu — std/front.nu acceptance.
//
// One thread: a lane's rest starts at the mark and shrinks as it moves, a
// view keeps the length it had when it was taken, and a buffer goes back
// to its pool with the last handle — not while a view still holds it —
// and only a buffer of the size asked for comes out again. Then a writer
// publishes 1000 units of two lanes while three threads read each unit as
// soon as it is there, 50 rounds over recycled buffers: a reader that saw
// an element before it was written would sum wrong. A writer that goes
// early wakes its readers with F. The panics name what was wrong.
// requires: live

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/front.nu`

@ show s label i x → v { ( nurl_print label ) ( nurl_println_int x ) }

// Lane 0 has eight elements a unit, lane 1 has two.
@ widths → ( Vec i ) {
    : ( Vec i ) per ( vec_new [i] )
    ( vec_push [i] per 8 )
    ( vec_push [i] per 2 )
    ^ per
}

@ first_seen ( Front i ) f i lane → i {
    : ( FrontView i ) v ( front_view [i] f )
    ^ ( slice_at [i] ( front_lane [i] v lane ) 0 )
}

@ one_thread → v {
    : ( FrontPool i ) pool ( front_pool [i] 1 )
    : ~ ( FrontWriter i ) w ( front_new_in [i] pool ( vec_zeroed [i] 40 ) 4 ( widths ) )
    ( show `rest 0:      ` ( slice_len [i] ( front_rest [i] w 0 ) ) )
    ( show `rest 1:      ` ( slice_len [i] ( front_rest [i] w 1 ) ) )
    ( slice_put [i] ( front_rest [i] w 0 ) 0 71 )
    ( slice_put [i] ( front_rest [i] w 1 ) 0 72 )
    ( front_publish [i] w 1 )
    : ( Front i ) f ( front_reader [i] w )
    ( show `units:       ` ( front_units [i] f ) )
    ( show `ready:       ` ( front_ready [i] f ) )
    ( show `lane 0:      ` ( first_seen f 0 ) )
    ( show `lane 1:      ` ( first_seen f 1 ) )
    : ( FrontView i ) old ( front_view [i] f )
    ( front_publish [i] w 2 )
    ( show `rest 0 now:  ` ( slice_len [i] ( front_rest [i] w 0 ) ) )
    ( show `old view:    ` ( slice_len [i] ( front_lane [i] old 0 ) ) )
    ( show `old seen:    ` ( front_seen [i] old ) )
    : ( FrontView i ) new ( front_view [i] f )
    ( show `new view:    ` ( slice_len [i] ( front_lane [i] new 0 ) ) )
}

// The writer and the reader are gone when this returns; the view is not.
@ only_view ( FrontPool i ) pool → ( FrontView i ) {
    : ~ ( FrontWriter i ) w ( front_new_in [i] pool ( vec_zeroed [i] 40 ) 4 ( widths ) )
    ( slice_put [i] ( front_rest [i] w 1 ) 1 9 )
    ( front_publish [i] w 4 )
    : ( Front i ) f ( front_reader [i] w )
    ^ ( front_view [i] f )
}

@ pooled ( FrontPool i ) pool i n → i {
    ^ ?? ( front_pool_take [i] pool n ) { T v → ( vec_len [i] v ) F → 0 }
}

@ recycling → v {
    : ( FrontPool i ) pool ( front_pool [i] 1 )
    {
        : ( FrontView i ) v ( only_view pool )
        ( show `while held:  ` ( pooled pool 40 ) )
        ( show `still there: ` ( slice_at [i] ( front_lane [i] v 1 ) 1 ) )
    }
    ( show `given back:  ` ( pooled pool 40 ) )
    { : ( FrontView i ) v ( only_view pool ) }
    ( show `other size:  ` ( pooled pool 41 ) )
    ( show `and gone:    ` ( pooled pool 40 ) )
}

// An element whose destructor panics when it is told to.
: Mine { b live }

% Drop Mine { @ drop Mine m → v { ? . m live { ( panic `a destructor` ) } {} } }

@ leave_one ( FrontPool Mine ) pool b live → v {
    : ( Vec Mine ) v ( vec_new [Mine] )
    ( vec_push [Mine] v @ Mine { live } )
    : ( Vec i ) per ( vec_new [i] )
    ( vec_push [i] per 1 )
    : ( FrontWriter Mine ) w ( front_new_in [Mine] pool v 1 per )
}

// A pool that lets go of a buffer it does not want is not left locked by a
// destructor that panics.
@ pool_after_panic → v {
    : ( FrontPool Mine ) pool ( front_pool [Mine] 4 )
    ( leave_one pool T )
    : !v PanicInfo r ( recover \ → v { ?? ( front_pool_take [Mine] pool 7 ) { T _ → {} F → {} } } )
    ( nurl_print ?? r { T _ → `no panic, ` F _ → `panicked, ` } )
    ( leave_one pool F )
    ?? ( front_pool_take [Mine] pool 1 ) {
        T _ → { ( nurl_print `usable\n` ) }
        F → { ( nurl_print `empty\n` ) }
    }
}

@ sum_units ( Front i ) f i units → i {
    : ~ i s 0
    : ~ i u 0
    ~ < u units {
        ? ! ( front_wait [i] f + u 1 ) { ^ -1 } {}
        : ( FrontView i ) see ( front_view [i] f )
        : ( Slice i ) a ( front_lane [i] see 0 )
        : ( Slice i ) b ( front_lane [i] see 1 )
        : ~ i k 0
        ~ < k 8 { = s + s ( slice_at [i] a + * u 8 k ) = k + k 1 }
        = s + s + ( slice_at [i] b * u 2 ) ( slice_at [i] b + 1 * u 2 )
        = u + u 1
    }
    ^ s
}

@ fill inout ( FrontWriter i ) w i units → v {
    : ~ i u 0
    ~ < u units {
        : ( Slice i ) a ( front_rest [i] w 0 )
        : ( Slice i ) b ( front_rest [i] w 1 )
        : ~ i k 0
        ~ < k 8 { ( slice_put [i] a k u ) = k + k 1 }
        ( slice_put [i] b 0 1 )
        ( slice_put [i] b 1 1 )
        ( front_publish [i] w 1 )
        = u + u 1
    }
}

@ four_threads → v {
    : ( FrontPool i ) pool ( front_pool [i] 2 )
    : ~ i wrong 0
    : ~ i reused 0
    : ~ i round 0
    ~ < round 50 {
        : ( Vec i ) buf ?? ( front_pool_take [i] pool 10000 ) { T v → { = reused + reused 1 v } F → ( vec_zeroed [i] 10000 ) }
        : ~ ( FrontWriter i ) w ( front_new_in [i] pool buf 1000 ( widths ) )
        : ( Channel i ) out ( chan_new [i] )
        : ( Vec Thread ) ts ( vec_new [Thread] )
        : ~ i t 0
        ~ < t 3 {
            : ( Front i ) f ( front_reader [i] w )
            ?? ( thread_spawn \ → v { : b _s ( chan_send [i] out ( sum_units f 1000 ) ) } ) {
                T th → { ( vec_push [Thread] ts th ) }
                F _ → { = wrong + wrong 1 }
            }
            = t + t 1
        }
        ( fill w 1000 )
        = t 0
        ~ < t ( vec_len [Thread] ts ) {
            ?? ( chan_recv [i] out ) { T v → { ? != v 3998000 { = wrong + wrong 1 } {} } F → { = wrong + wrong 1 } }
            = t + t 1
        }
        ~ th ts { ( thread_join th ) }
        = round + round 1
    }
    ( show `wrong sums:  ` wrong )
    ( nurl_print ? > reused 0 `reused:      yes\n` `reused:      no\n` )
}

@ gives_up → ( Front i ) {
    : ~ ( FrontWriter i ) w ( front_new [i] ( vec_zeroed [i] 40 ) 4 ( widths ) )
    ( front_publish [i] w 2 )
    ^ ( front_reader [i] w )
}

@ said s label ! v PanicInfo r → v {
    ( nurl_print label )
    ?? r { T _ → { ( nurl_print `no panic\n` ) } F p → { ( nurl_print ( string_data . p msg ) ) ( nurl_print `\n` ) } }
}

@ main → i {
    ( one_thread )
    ( recycling )
    ( nurl_print `after one:   ` )
    ( pool_after_panic )
    ( four_threads )
    : ( Front i ) f ( gives_up )
    ( nurl_print ? ( front_wait [i] f 2 ) `published:   yes\n` `published:   no\n` )
    ( nurl_print ? ( front_wait [i] f 3 ) `the rest:    yes\n` `the rest:    no\n` )
    ( said `too many:    ` ( recover \ → v { : ~ ( FrontWriter i ) w ( front_new [i] ( vec_zeroed [i] 40 ) 4 ( widths ) ) ( front_publish [i] w 5 ) } ) )
    ( said `wait past:   ` ( recover \ → v { : b _w ( front_wait [i] f 5 ) } ) )
    ( said `wrong size:  ` ( recover \ → v { : ( FrontWriter i ) w ( front_new [i] ( vec_zeroed [i] 41 ) 4 ( widths ) ) } ) )
    ^ 0
}

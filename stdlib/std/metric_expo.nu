// stdlib/std/metric_expo.nu — an exponential histogram: buckets whose bounds
// are powers of 2^(2^-scale), as fine as the values' range lets them be
// (opentelemetry.io/docs/specs/otel/metrics/data-model/#exponentialhistogram).
//
// Bucket k holds what is above base^k and at most base^(k+1). A histogram
// starts with the finest scale. When its values spread over more buckets than
// it may have, pairs of neighbours become one, which halves the resolution and
// puts no value into a wrong bucket.
//
// One thread at a time changes one: `busy` is a lock held for a few
// instructions. (stdlib/std/metric_data.nu gives a group of threads each one of
// its own.)

$ `stdlib/core/mem.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/brief_lock.nu`
$ `stdlib/std/floatbits.nu`

// Most buckets on one side of zero, and the finest scale.
: i METRIC_EXPO_SIZE 160
: i METRIC_EXPO_SCALE 20

// (Not stdlib/std/float.nu: every program that serves HTTP has this file, and
// one with a `round` of its own could not have the C library's beside it.)
& `c` @ nurl_det_log f x → f

@ _metric_inf → f { ^ / 1.0 0.0 }

// Buckets `low` to `high`; none where high < low. counts[0] is bucket low's.
: MetricExpoSide { i low i high ( Vec i ) counts }

: MetricExpo {
    i busy i scale i zero f sum f least f greatest
    f since_least f since_greatest  // since a reader last asked
    MetricExpoSide up MetricExpoSide down
}

@ __side_new → MetricExpoSide { ^ @ MetricExpoSide { 0 -1 ( vec_zeroed [i] METRIC_EXPO_SIZE ) } }

@ metric_expo_new → MetricExpo {
    : f inf ( _metric_inf )
    ^ @ MetricExpo { 0 METRIC_EXPO_SCALE 0 0.0 inf - 0.0 inf inf - 0.0 inf ( __side_new ) ( __side_new ) }
}

// One in memory that is all zeros, and the end of it.
@ metric_expo_init * MetricExpo e → v { = . e 0 ( metric_expo_new ) }

@ metric_expo_done * MetricExpo e → v {
    : MetricExpo whole . e 0
    ( mem_take whole )
}

// The bucket of x, above zero and finite. (Numbers below the smallest normal
// one count as that.)
@ metric_expo_index f x i scale → i {
    : i bits ( f64_to_bits x )
    : i raw & >> bits 52 2047
    : i e ? == raw 0 -1022 - raw 1023
    : i fraction ? == raw 0 0 & bits 4503599627370495
    // A power of two is its bucket's upper bound.
    ? == fraction 0 { ^ ? > scale 0 - << e scale 1 >> - e 1 - 0 scale } {}
    ? <= scale 0 { ^ >> e - 0 scale } {}
    : i first << e scale
    : i steps << 1 scale
    // (1 / ln 2)
    : i within # i * ( nurl_det_log ( bits_to_f64 | fraction 4607182418800017408 ) ) * 1.4426950408889634 # f steps
    ^ + first ? < within steps within - steps 1
}

@ __side_empty MetricExpoSide s → b { ^ < . s high . s low }

// The side with 2^by neighbours made one.
@ __side_coarser inout MetricExpoSide s i by → v {
    ? || == by 0 ( __side_empty s ) { ^ } {}
    : i low >> . s low by
    : ~ i k . s low
    ~ <= k . s high {
        : i n ( vec_at [i] . s counts - k . s low )
        ( vec_put [i] . s counts - k . s low 0 )
        : i to - >> k by low
        ( vec_put [i] . s counts to + n ( vec_at [i] . s counts to ) )
        = k + k 1
    }
    = . s low low
    = . s high >> . s high by
}

// How much coarser the side has to be for buckets `low` to `high` to fit in.
@ __side_needs MetricExpoSide s i low i high → i {
    : i from ? && ! ( __side_empty s ) < . s low low . s low low
    : i to ? && ! ( __side_empty s ) > . s high high . s high high
    : ~ i by 0
    ~ >= - >> to by >> from by METRIC_EXPO_SIZE { = by + by 1 }
    ^ by
}

// `n` more in bucket k, for which there is room.
@ __side_count inout MetricExpoSide s i k i n → v {
    ? ( __side_empty s ) { = . s low k = . s high k } {}
    ? < k . s low {
        : i by - . s low k
        : ~ i j - . s high . s low
        ~ >= j 0 {
            ( vec_put [i] . s counts + j by ( vec_at [i] . s counts j ) )
            ( vec_put [i] . s counts j 0 )
            = j - j 1
        }
        = . s low k
    } {}
    ? > k . s high { = . s high k } {}
    ( vec_put [i] . s counts - k . s low + n ( vec_at [i] . s counts - k . s low ) )
}

@ __expo_coarser inout MetricExpo e i by → v {
    ? == by 0 { ^ } {}
    = . e scale - . e scale by
    ( __side_coarser . e up by )
    ( __side_coarser . e down by )
}

@ metric_expo_record * MetricExpo at f x → v {
    : ~ * MetricExpo e at
    ( _brief_lock # *u e )
    ? == x 0.0 { = . e zero + . e zero 1 } {
        : b positive > x 0.0
        : ~ i k ( metric_expo_index ? positive x - 0.0 x . e scale )
        : i by ? positive ( __side_needs . e up k k ) ( __side_needs . e down k k )
        ( __expo_coarser . e 0 by )
        = k >> k by
        ? positive { ( __side_count . e up k 1 ) } { ( __side_count . e down k 1 ) }
    }
    = . e sum + . e sum x
    ? < x . e least { = . e least x } {}
    ? > x . e greatest { = . e greatest x } {}
    ? < x . e since_least { = . e since_least x } {}
    ? > x . e since_greatest { = . e since_greatest x } {}
    ( _brief_unlock # *u e )
}

// ── reading ────────────────────────────────────────────────────────

// What `from` holds, added to `into`, which nobody else has. `take`: least and
// greatest since the last time are asked for, and start anew.
@ metric_expo_merge inout MetricExpo into * MetricExpo from b take → v {
    ( _brief_lock # *u from )
    : ~ MetricExpo copy @ MetricExpo {
        0 . from scale . from zero . from sum . from least . from greatest . from since_least . from since_greatest
        @ MetricExpoSide { . . from up low . . from up high ( vec_clone [i] . . from up counts ) }
        @ MetricExpoSide { . . from down low . . from down high ( vec_clone [i] . . from down counts ) }
    }
    ? take {
        = . from since_least ( _metric_inf )
        = . from since_greatest - 0.0 ( _metric_inf )
    } {}
    ( _brief_unlock # *u from )

    : i scale ? < . copy scale . into scale . copy scale . into scale
    ( __expo_coarser copy - . copy scale scale )
    ( __expo_coarser into - . into scale scale )
    : i up ? ( __side_empty . copy up ) 0 ( __side_needs . into up . . copy up low . . copy up high )
    : i down ? ( __side_empty . copy down ) 0 ( __side_needs . into down . . copy down low . . copy down high )
    : i by ? > up down up down
    ( __expo_coarser copy by )
    ( __expo_coarser into by )
    ( __side_merge . into up . copy up )
    ( __side_merge . into down . copy down )
    = . into zero + . into zero . copy zero
    = . into sum + . into sum . copy sum
    ? < . copy least . into least { = . into least . copy least } {}
    ? > . copy greatest . into greatest { = . into greatest . copy greatest } {}
    ? < . copy since_least . into since_least { = . into since_least . copy since_least } {}
    ? > . copy since_greatest . into since_greatest { = . into since_greatest . copy since_greatest } {}
}

@ __side_merge inout MetricExpoSide into MetricExpoSide from → v {
    : ~ i k . from low
    ~ <= k . from high {
        : i n ( vec_at [i] . from counts - k . from low )
        ? != n 0 { ( __side_count into k n ) } {}
        = k + k 1
    }
}

// `now` less what it was: what came in between. (An older one is never finer.)
@ metric_expo_since inout MetricExpo now inout MetricExpo was → v {
    ( __expo_coarser was - . was scale . now scale )
    = . now zero - . now zero . was zero
    = . now sum - . now sum . was sum
    ( __side_less . now up . was up )
    ( __side_less . now down . was down )
}

@ __side_less inout MetricExpoSide now MetricExpoSide was → v {
    : ~ i k . was low
    ~ <= k . was high {
        : i at - k . now low
        ( vec_put [i] . now counts at - ( vec_at [i] . now counts at ) ( vec_at [i] . was counts - k . was low ) )
        = k + k 1
    }
}

// The buckets of a side that hold something, from the first to the last: the
// first one's number in `from`.
@ metric_expo_buckets MetricExpoSide s inout i from → ( Vec i ) {
    : ~ i a 0
    : ~ i b - . s high . s low
    ~ && <= a b == 0 ( vec_at [i] . s counts a ) { = a + a 1 }
    ~ && <= a b == 0 ( vec_at [i] . s counts b ) { = b - b 1 }
    = from ? <= a b + . s low a 0
    : ( Vec i ) out ( vec_new [i] )
    ~ <= a b { ( vec_push [i] out ( vec_at [i] . s counts a ) ) = a + a 1 }
    ^ out
}

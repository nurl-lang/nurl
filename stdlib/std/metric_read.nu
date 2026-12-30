// stdlib/std/metric_read.nu — reading what stdlib/std/metric.nu has kept: every
// instrument with a point for each of its series.
//
//   : MetricReader r ( metric_reader F F )
//   ~ shot ( metric_read r ) { … ~ point . shot points { … } }
//
// Two readers do not disturb each other: what is kept are sums since the
// start, and a reader that wants what came since it last asked (`delta`)
// remembers what it was told.

$ `stdlib/core/mem.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/hash_keyed.nu`
$ `stdlib/std/log.nu`
$ `stdlib/std/metric_data.nu`
$ `stdlib/std/metric_expo.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/thread.nu`

: MetricPoint {
    ( Vec u ) attrs  // KeyValue messages, by key
    i start_ns
    i time_ns
    i n  // a number, whole…
    f x  // …or double; a histogram's sum
    i count  // a histogram's
    b extremes  // are the next two known?
    f least f greatest
    ( Vec i ) buckets  // …a count for each bound, and one for what is above
    ? MetricExpo expo  // …or these
}

: MetricShot {
    Metric metric
    b delta
    ( Vec MetricPoint ) points
}

// `delta`: of counters and histograms, what came since the last time;
// `delta_observed`: of counters that a callback is asked for, too.
: MetricReader { b delta b delta_observed ( Locked MetricReaderState ) state }

// What the reader was told, by a series' number: its words.
: MetricReaderState { i last_ns ( Vec ( Vec i ) ) was ( Vec MetricWas ) seen }

// …and of an instrument that is observed, by its address.
: MetricWas { i metric i last_ns ( Vec MetricPoint ) points }

@ metric_reader b delta b delta_observed → MetricReader {
    ^ @ MetricReader { delta delta_observed ( locked_new [MetricReaderState] @ MetricReaderState { 0 ( vec_new [( Vec i )] ) ( vec_new [MetricWas] ) } ) }
}

@ metric_read MetricReader r → ( Vec MetricShot ) {
    : ( Vec Metric ) all ( metric_all )
    : i now ( nurl_realtime_ns )
    : ~ MetricReaderState state ( locked_take [MetricReaderState] . r state )
    : ( Vec MetricShot ) out ( vec_new [MetricShot] )
    ~ m all {
        : *MetricImpl p ( _metric m )
        ? && ( _metric_planned p ) . . p plan kept {
            : b falls || == . p kind METRIC_UP_DOWN == . p kind METRIC_GAUGE
            ?? . p observe {
                T callback → {
                    : b delta && . r delta_observed ! falls
                    : ( Vec MetricPoint ) points ( __read_observed state p callback delta now )
                    ( vec_push [MetricShot] out @ MetricShot { ( mem_dup m ) delta points } )
                }
                F → {
                    : b delta && . r delta ! falls
                    : ( Vec MetricPoint ) points ( __read_series state p delta now )
                    ( vec_push [MetricShot] out @ MetricShot { ( mem_dup m ) delta points } )
                }
            }
        } {}
    }
    = . state last_ns now
    ( locked_restore [MetricReaderState] . r state state )
    ^ out
}

// ── series ─────────────────────────────────────────────────────────

@ __point_new * MetricSeries s i now → MetricPoint {
    ^ @ MetricPoint { ( vec_clone [u] . s attrs ) . s start_ns now 0 0.0 0 F 0.0 0.0 ( vec_new [i] ) @ ?MetricExpo { F } }
}

@ __read_series inout MetricReaderState state * MetricImpl p b delta i now → ( Vec MetricPoint ) {
    ( mutex_lock . p grow )
    : ( Vec i ) series ( vec_clone [i] . p series )
    ( mutex_unlock . p grow )
    : ( Vec MetricPoint ) out ( vec_new [MetricPoint] )
    : i since ? > . state last_ns . p made_ns . state last_ns . p made_ns
    ~ at series {
        : *MetricSeries s # *MetricSeries at
        : ~ MetricPoint point ( __point_new s now )
        : b any ? . s exponential ( __read_expo state s point delta ) ? == . s kind METRIC_HISTOGRAM
        ( __read_histogram state s point delta ) ( __read_number state p s point delta )
        ? any {
            ? delta { = . point start_ns since } {}
            ( vec_push [MetricPoint] out point )
        } {}
    }
    ^ out
}

// What the reader knows of a series, `words` numbers; zeros the first time.
@ __was inout MetricReaderState state i number i words → ( Vec i ) {
    ~ <= ( vec_len [( Vec i )] . state was ) number { ( vec_push [( Vec i )] . state was ( vec_new [i] ) ) }
    : ( Vec i ) w ( vec_at [( Vec i )] . state was number )
    ~ < ( vec_len [i] w ) words { ( vec_push [i] w 0 ) }
    ^ ( vec_clone [i] w )
}

// (Series without a measurement are none: the two an instrument starts with,
// and, for a delta, one that was not measured since.)
@ __read_number inout MetricReaderState state * MetricImpl p * MetricSeries s inout MetricPoint point b delta → b {
    ? == . s kind METRIC_GAUGE {
        : i c ( _metric_cell s 0 )
        ? == c 0 { ^ F } {}
        : i when ( _metric_word + c 8 )
        ? == when 0 { ^ F } {}
        : i word ( _metric_word c )
        ? . p whole { = . point n word } { = . point x ( bits_to_f64 word ) }
        = . point time_ns when
        ^ T
    } {}
    : ~ b any F
    : ~ b by_zero F
    : ~ i n 0
    : ~ f x 0.0
    : ~ i k 0
    ~ < k _METRIC_CELLS {
        : i c ( _metric_cell s k )
        ? != c 0 {
            = any T
            ? . p whole { = n + n ( _metric_word c ) } { = x + x ( bits_to_f64 ( _metric_word c ) ) }
            ? delta { ? != 0 ( _metric_word_swap + c 8 0 ) { = by_zero T } {} } {}
        } {}
        = k + k 1
    }
    ? ! any { ^ F } {}
    ? delta {
        : ( Vec i ) was ( __was state . s number 1 )
        : i before ( vec_at [i] was 0 )
        ( vec_put [i] ( vec_at [( Vec i )] . state was . s number ) 0 ? . p whole n ( f64_to_bits x ) )
        ? . p whole { = n - n before } { = x - x ( bits_to_f64 before ) }
        ? && && == n 0 == x 0.0 ! by_zero { ^ F } {}
    } {}
    = . point n n
    = . point x x
    ^ T
}

@ __read_histogram inout MetricReaderState state * MetricSeries s inout MetricPoint point b delta → b {
    : i n_buckets + ( vec_len [f] . s bounds ) 1
    : ( Vec i ) buckets ( vec_zeroed [i] n_buckets )
    : ~ f sum 0.0
    : ~ f least ( float_inf )
    : ~ f greatest - 0.0 ( float_inf )
    : ~ i k 0
    ~ < k _METRIC_CELLS {
        : i c ( _metric_cell s k )
        ? != c 0 {
            : ~ i j 0
            ~ < j n_buckets {
                ( vec_put [i] buckets j + ( vec_at [i] buckets j ) ( _metric_word + c * 8 + _METRIC_HISTOGRAM_HEAD j ) )
                = j + j 1
            }
            = sum + sum ( bits_to_f64 ( _metric_word c ) )
            : f low ? delta ( _metric_word_swap_f + c 24 ( float_inf ) ) ( bits_to_f64 ( _metric_word + c 8 ) )
            : f high ? delta ( _metric_word_swap_f + c 32 - 0.0 ( float_inf ) ) ( bits_to_f64 ( _metric_word + c 16 ) )
            ? < low least { = least low } {}
            ? > high greatest { = greatest high } {}
        } {}
        = k + k 1
    }
    ? delta {
        : ( Vec i ) was ( __was state . s number + n_buckets 1 )
        : ( Vec i ) now ( vec_with_cap [i] + n_buckets 1 )
        ( vec_push [i] now ( f64_to_bits sum ) )
        = sum - sum ( bits_to_f64 ( vec_at [i] was 0 ) )
        = k 0
        ~ < k n_buckets {
            : i n ( vec_at [i] buckets k )
            ( vec_push [i] now n )
            ( vec_put [i] buckets k - n ( vec_at [i] was + k 1 ) )
            = k + k 1
        }
        ( vec_put [( Vec i )] . state was . s number now )
    } {}
    : ~ i count 0
    ~ n buckets { = count + count n }
    ? == count 0 { ^ F } {}
    = . point count count
    = . point x sum
    = . point extremes <= least greatest
    = . point least least
    = . point greatest greatest
    = . point buckets buckets
    ^ T
}

@ __read_expo inout MetricReaderState state * MetricSeries s inout MetricPoint point b delta → b {
    : ~ MetricExpo all ( metric_expo_new )
    : ~ i k 0
    ~ < k _METRIC_CELLS {
        : i c ( _metric_cell s k )
        ? != c 0 { ( metric_expo_merge all # *MetricExpo c delta ) } {}
        = k + k 1
    }
    : f low ? delta . all since_least . all least
    : f high ? delta . all since_greatest . all greatest
    ? delta {
        : ( Vec i ) was ( __was state . s number 0 )
        : ( Vec i ) now ( __expo_words all )
        ? > ( vec_len [i] was ) 0 {
            : ~ MetricExpo before ( __expo_of_words was )
            ( metric_expo_since all before )
        } {}
        ( vec_put [( Vec i )] . state was . s number now )
    } {}
    : i count + . all zero + ( __side_total . all up ) ( __side_total . all down )
    ? == count 0 { ^ F } {}
    = . point count count
    = . point x . all sum
    = . point extremes <= low high
    = . point least low
    = . point greatest high
    = . point expo @ ?MetricExpo { T all }
    ^ T
}

@ __side_total MetricExpoSide s → i {
    : ~ i n 0
    ~ c . s counts { = n + n c }
    ^ n
}

// An exponential histogram as numbers, and back.
@ __expo_words MetricExpo e → ( Vec i ) {
    : ( Vec i ) w ( vec_new [i] )
    ( vec_push [i] w . e scale )
    ( vec_push [i] w . e zero )
    ( vec_push [i] w ( f64_to_bits . e sum ) )
    ( __side_words w . e up )
    ( __side_words w . e down )
    ^ w
}

@ __side_words ( Vec i ) w MetricExpoSide s → v {
    ( vec_push [i] w . s low )
    ( vec_push [i] w . s high )
    ~ c . s counts { ( vec_push [i] w c ) }
}

@ __expo_of_words ( Vec i ) w → MetricExpo {
    : ~ MetricExpo e ( metric_expo_new )
    = . e scale ( vec_at [i] w 0 )
    = . e zero ( vec_at [i] w 1 )
    = . e sum ( bits_to_f64 ( vec_at [i] w 2 ) )
    ( __side_of_words . e up w 3 )
    ( __side_of_words . e down w + 5 METRIC_EXPO_SIZE )
    ^ e
}

@ __side_of_words inout MetricExpoSide s ( Vec i ) w i from → v {
    = . s low ( vec_at [i] w from )
    = . s high ( vec_at [i] w + from 1 )
    : ~ i k 0
    ~ < k METRIC_EXPO_SIZE {
        ( vec_put [i] . s counts k ( vec_at [i] w + + from 2 k ) )
        = k + k 1
    }
}

// ── callbacks ──────────────────────────────────────────────────────

@ __read_observed inout MetricReaderState state * MetricImpl p ( Arc ( @ v MetricObserver ) ) callback b delta i now → ( Vec MetricPoint ) {
    : MetricObserver o ( _metric_observer )
    : ( @ v MetricObserver ) ask ( arc_get [( @ v MetricObserver )] callback )
    ?? ( recover \ → v { ( ask o ) } ) {
        T _ → {}
        F e → { ( log_warnf2 `metrics: the callback of {} stopped: {}` ( string_data . p name ) ( string_data . e msg ) ) }
    }
    : i metric # i p
    : ~ MetricWas was ( __was_seen state metric )
    : i since ? > . was last_ns 0 . was last_ns . p made_ns
    : ( Vec MetricPoint ) out ( __points_of p ( _metric_seen o ) )
    // A series that was there goes on from where it started; a new one
    // started after the last time.
    : ( Vec MetricPoint ) kept ( mem_dup out )
    : ( Vec i ) places ( __places_of out )
    : ( Vec i ) old_places ( __places_of . was points )
    : ~ i k 0
    ~ < k ( vec_len [MetricPoint] out ) {
        : ~ MetricPoint point ( mem_dup ( vec_at [MetricPoint] out k ) )
        = . point time_ns now
        = . point start_ns since
        : i before ( __point_like old_places . was points . point attrs )
        ? >= before 0 {
            : MetricPoint old ( vec_at [MetricPoint] . was points before )
            : b paused != . old time_ns . was last_ns
            ? delta {
                // (A sum that fell was started over.)
                ? . p whole { ? >= . point n . old n { = . point n - . point n . old n } {} } { ? >= . point x . old x { = . point x - . point x . old x } {} }
                // (One that paused goes on from there: a series of its own,
                // with a start of its own, but the same sum.)
            } { ? ! paused { = . point start_ns . old start_ns } {} }
        } {}
        : ~ MetricPoint keep ( mem_dup ( vec_at [MetricPoint] kept k ) )
        = . keep start_ns . point start_ns
        = . keep time_ns now
        ( vec_put [MetricPoint] kept k keep )
        ( vec_put [MetricPoint] out k point )
        = k + k 1
    }
    // Those it did not name this time are remembered too, up to a limit: named
    // again, only what came on top since is new.
    ~ old . was points {
        ? && < ( vec_len [MetricPoint] kept ) * 2 . . p plan series_max < ( __point_like places out . old attrs ) 0 {
            ( vec_push [MetricPoint] kept ( mem_dup old ) )
        } {}
    }
    = . was points kept
    = . was last_ns now
    ( __seen_was state was )
    ^ out
}

@ __was_seen inout MetricReaderState state i metric → MetricWas {
    ~ w . state seen { ? == . w metric metric { ^ ( mem_dup w ) } {} }
    ^ @ MetricWas { metric 0 ( vec_new [MetricPoint] ) }
}

@ __seen_was inout MetricReaderState state sink MetricWas was → v {
    : ~ i k 0
    ~ < k ( vec_len [MetricWas] . state seen ) {
        ? == . ( vec_at [MetricWas] . state seen k ) metric . was metric { ( vec_put [MetricWas] . state seen k was ) ^ } {}
        = k + k 1
    }
    ( vec_push [MetricWas] . state seen was )
}

// Where each set of attributes is among a list of points: slots, a power of two
// of them and more than twice as many as points, a point's place + 1 in each.
@ __places_for i points → ( Vec i ) {
    : ~ i n 8
    ~ <= n * points 2 { = n * n 2 }
    ^ ( vec_zeroed [i] n )
}

@ __places_of ( Vec MetricPoint ) points → ( Vec i ) {
    : ( Vec i ) places ( __places_for ( vec_len [MetricPoint] points ) )
    : ~ i k 0
    ~ < k ( vec_len [MetricPoint] points ) {
        ( vec_put [i] places ( __place places points . ( vec_at [MetricPoint] points k ) attrs ) + k 1 )
        = k + k 1
    }
    ^ places
}

// The slot of the point with these attributes, or the empty one where it would be.
@ __place ( Vec i ) places ( Vec MetricPoint ) points ( Vec u ) attrs → i {
    : ( Slice u ) want ( slice_from_vec [u] attrs )
    : i mask - ( vec_len [i] places ) 1
    : ~ i k & ( hash_untrusted_bytes want ) mask
    ~ T {
        : i at ( vec_at [i] places k )
        ? == at 0 { ^ k } {}
        ? ( slice_bytes_eq ( slice_from_vec [u] . ( vec_at [MetricPoint] points - at 1 ) attrs ) want ) { ^ k } {}
        = k & + k 1 mask
    }
    ^ 0
}

// The place among `points` of the one with these attributes, -1 for none.
@ __point_like ( Vec i ) places ( Vec MetricPoint ) points ( Vec u ) attrs → i {
    ^ - ( vec_at [i] places ( __place places points attrs ) ) 1
}

// A point for each set of attributes the callback named: of one it named
// twice, or that the plan makes one, a gauge's last and any other's sum. The
// first `series_max` of them, and one for the rest.
@ __points_of * MetricImpl p ( Vec MetricSeen ) seen → ( Vec MetricPoint ) {
    : ( Vec MetricPoint ) out ( vec_new [MetricPoint] )
    : ( Vec i ) places ( __places_for ( vec_len [MetricSeen] seen ) )
    ~ s seen {
        : ~ ( Vec u ) attrs ( _metric_attrs_canonical ( slice_from_vec [u] . s attrs ) . . p plan keys )
        : ~ i at ( __point_like places out attrs )
        ? && < at 0 >= ( vec_len [MetricPoint] out ) . . p plan series_max {
            : ~ OtelAttrs rest ( otel_attrs )
            ( otel_attr_bool rest `otel.metric.overflow` T )
            = attrs ( vec_clone [u] . rest bytes )
            = at ( __point_like places out attrs )
        } {}
        ? < at 0 {
            ( vec_put [i] places ( __place places out attrs ) + 1 ( vec_len [MetricPoint] out ) )
            ( vec_push [MetricPoint] out @ MetricPoint { attrs 0 0 . s n . s x 0 F 0.0 0.0 ( vec_new [i] ) @ ?MetricExpo { F } } )
        } {
            : ~ MetricPoint point ( mem_dup ( vec_at [MetricPoint] out at ) )
            ? == . p kind METRIC_GAUGE {
                = . point n . s n
                = . point x . s x
            } {
                = . point n + . point n . s n
                = . point x + . point x . s x
            }
            ( vec_put [MetricPoint] out at point )
        }
    }
    ^ out
}

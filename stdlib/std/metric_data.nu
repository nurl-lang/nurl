// stdlib/std/metric_data.nu — where the numbers of stdlib/std/metric.nu are
// kept, and how whoever exports them reads them.
//
// Programs and libraries use stdlib/std/metric.nu. This file is for what
// stands behind it: packages/otel, which sends metrics to a backend, and
// stdlib/ext/prometheus.nu, which answers a scrape.
//
// An instrument has a series for each set of attributes it was given. A
// series is found in a table that is read without a lock and grows by being
// replaced; one that is there stays for the rest of the program. Its number
// lies in cells, one for each of a few groups of threads, so that threads
// that count at once do not write the same memory: a measurement changes one
// cell with a few atomic instructions, and reading adds the cells up.
//
// Attributes that name one set in another order, or that a view reduces to
// the same set, find the same series: the table holds each spelling it has
// met as an entry of its own, up to a limit.

$ `stdlib/core/mem.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/hash_keyed.nu`
$ `stdlib/std/metric_expo.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/otlp_wire.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`

: i METRIC_COUNTER 1
: i METRIC_UP_DOWN 2
: i METRIC_GAUGE 3
: i METRIC_HISTOGRAM 4

// ── what is wanted of an instrument ────────────────────────────────

: i METRIC_SERIES_MAX 2000

: MetricPlan {
    b kept  // F: its measurements are dropped
    i series_max
    b exponential  // a histogram's buckets: by powers of two, not by bounds
    ( Vec f ) bounds
    ? ( Vec String ) keys  // the attributes to tell series apart by; F: all
}

// ── a series ───────────────────────────────────────────────────────

: i _METRIC_CELLS 8

// `attrs`: KeyValue messages, by key. `start_ns`: its first measurement.
// `c0` and on: the cells' addresses, 0 until a thread of the group measures.
: MetricSeries {
    ( Vec u ) attrs i start_ns i number i kind i words b exponential ( Vec f ) bounds
    i c0 i c1 i c2 i c3 i c4 i c5 i c6 i c7
}

// A cell, by the word:
//   a counter, up or down     its sum, as whole or as double, and whether it was
//                             measured with 0, which the sum does not show
//   a gauge (one cell only)   the last value, and when it was set, 0 never
//   a histogram               sum, least, greatest, least and greatest since a
//                             reader last asked, then a count a bucket
//   an exponential one        a MetricExpo
: i _METRIC_HISTOGRAM_HEAD 5

& `c` @ nurl_atomic_f64_add sync *u p f x → v

& `c` @ nurl_atomic_f64_min sync *u p f x → v

& `c` @ nurl_atomic_f64_max sync *u p f x → v

// ── an instrument ──────────────────────────────────────────────────

// What a callback has seen, given to it by the collection that asks.
: MetricSeen { ( Vec u ) attrs i n f x }

: MetricObserver { ( Shared ( Vec MetricSeen ) ) ctl }

@ MetricObserver_share MetricObserver o → MetricObserver { ^ @ MetricObserver { ( shared_clone [( Vec MetricSeen )] . o ctl ) } }

@ MetricObserver_drop sink MetricObserver o → v {}

@ _metric_observer → MetricObserver { ^ @ MetricObserver { ( shared_new [( Vec MetricSeen )] ( vec_new [MetricSeen] ) ) } }

@ _metric_seen MetricObserver o → ( Vec MetricSeen ) { ^ . ( shared_ptr [( Vec MetricSeen )] . o ctl ) 0 }

// `table`, `plain` (the series without attributes): 0 while nobody collects,
// and for an instrument nobody wants.
: MetricImpl {
    i table
    i plain
    i kind
    b whole  // whole numbers, not doubles
    i scope
    String name
    String unit
    String description
    ( Vec f ) bounds
    ? ( Arc ( @ v MetricObserver ) ) observe
    i made_ns
    Mutex grow
    MetricPlan plan
    ( Vec i ) series  // every one there is, by address: `grow` guards it
    i overflow
    i full  // 1: there are as many series as there may be
    i planned  // 1: `plan` is set, and stays
}

: Metric { ( Shared MetricImpl ) ctl }

// SAFETY: (of both) what changes in a MetricImpl as threads measure is `table`,
// `plain`, `full` and `planned`, words read and written with atomic
// instructions, and `series` and the rest of a table's making, under `grow`.
// An entry, a series and a cell are complete before the word that leads to
// them is stored, and stay. `plan` and `overflow` are set once, before
// `table` and `planned` are, and read behind one of them. Neither promise is
// derived, for the count and the words lie behind addresses.
unsafe % Send Metric {}

// SAFETY: as Send, above.
% Sync Metric {}

@ Metric_share Metric m → Metric { ^ @ Metric { ( shared_clone [MetricImpl] . m ctl ) } }

@ Metric_drop sink Metric m → v {}

@ _metric Metric m → *MetricImpl { ^ ( shared_ptr [MetricImpl] . m ctl ) }

@ metric_kind Metric m → i { ^ . ( _metric m ) kind }

@ metric_is_whole Metric m → b { ^ . ( _metric m ) whole }

@ metric_scope Metric m → i { ^ . ( _metric m ) scope }

@ metric_name Metric m → String { ^ ( string_clone . ( _metric m ) name ) }

@ metric_unit Metric m → String { ^ ( string_clone . ( _metric m ) unit ) }

@ metric_description Metric m → String { ^ ( string_clone . ( _metric m ) description ) }

// The bounds of a histogram's buckets, and whether they are powers of two.
// None, and F, while nobody collects.
@ metric_bounds Metric m → ( Vec f ) {
    : *MetricImpl p ( _metric m )
    ^ ? ( _metric_planned p ) ( vec_clone [f] . . p plan bounds ) ( vec_new [f] )
}

@ metric_is_exponential Metric m → b {
    : *MetricImpl p ( _metric m )
    ^ && ( _metric_planned p ) . . p plan exponential
}

inline @ __planned_word * MetricImpl p → *u { ^ # *u + # i p ( mem_offset_of [MetricImpl] planned ) }

// May `plan` be read? (Another thread may be setting it.)
inline @ _metric_planned * MetricImpl p → b { ^ != 0 ( nurl_atomic_i64_load ( __planned_word p ) ) }

@ metric_same Metric a Metric b → b { ^ == # i ( _metric a ) # i ( _metric b ) }

inline @ _metric_plain * MetricImpl p → i { ^ ( nurl_atomic_i64_load # *u + # i p ( mem_offset_of [MetricImpl] plain ) ) }

inline @ _metric_table * MetricImpl p → i { ^ ( nurl_atomic_i64_load # *u p ) }

@ _metric_word_store * u word i x → v { ( nurl_atomic_i64_store word x ) }

// ── attributes, by key ─────────────────────────────────────────────

// Where each KeyValue of `all` begins, by key; those not in `keys` left out.
@ __fields_by_key ( Slice u ) all ? ( Vec String ) keys → ( Vec i ) {
    : ( Vec i ) at ( vec_new [i] )
    : ~ i p 0
    ~ < p . all len {
        : ~ i body + p 1
        : i n ( _wire_varint_at all body )
        : ( Slice u ) key ( __key_at all p )
        : b wanted ?? keys { T ks → ( __key_among ks key ) F → T }
        ? wanted {
            : ~ i k ( vec_len [i] at )
            ~ && > k 0 > 0 ( __bytes_cmp key ( __key_at all ( vec_at [i] at - k 1 ) ) ) { = k - k 1 }
            ( vec_insert [i] at k p )
        } {}
        = p + body n
    }
    ^ at
}

// The key of the KeyValue field at `p`.
@ __key_at ( Slice u ) all i p → ( Slice u ) {
    : ~ i at + p 1
    : i _n ( _wire_varint_at all at )
    = at + at 1
    : i kn ( _wire_varint_at all at )
    ^ ( slice_window [u] all at kn )
}

@ __key_among ( Vec String ) keys ( Slice u ) key → b {
    ~ k keys { ? ( slice_bytes_eq ( string_bytes k ) key ) { ^ T } {} }
    ^ F
}

@ __bytes_cmp ( Slice u ) a ( Slice u ) b → i {
    : i n ? < . a len . b len . a len . b len
    : ~ i k 0
    ~ < k n {
        : i d - ( slice_byte a k ) ( slice_byte b k )
        ? != d 0 { ^ d } {}
        = k + k 1
    }
    ^ - . a len . b len
}

// The set `raw` names, in the one spelling a series goes by.
@ _metric_attrs_canonical ( Slice u ) raw ? ( Vec String ) keys → ( Vec u ) {
    : ( Vec u ) out ( vec_with_cap [u] . raw len )
    : ( Vec i ) at ( __fields_by_key raw keys )
    ~ p at {
        : ~ i body + p 1
        : i n ( _wire_varint_at raw body )
        ( otlp_push out ( slice_window [u] raw p - + body n p ) )
    }
    ^ out
}

// ── the table ──────────────────────────────────────────────────────

// Slots, a power of two of them: an entry's address, or 0. `before`: the
// table this one took the place of. A thread may still be reading that, so
// it stays; all of them together are less than twice the last.
: MetricTable { i mask i entries i before }

: MetricEntry { i hash i series ( Vec u ) raw }

@ __table_new i slots i before → i {
    : *MetricTable t # *MetricTable ( nurl_zalloc + Z MetricTable * slots 8 )
    = . t mask - slots 1
    = . t before before
    ^ # i t
}

inline @ __slot i table i k → *u { ^ # *u + + table Z MetricTable * k 8 }

// The series `raw` leads to, 0 for none.
@ _metric_find i table i hash ( Slice u ) raw → i {
    : *MetricTable t # *MetricTable table
    : ~ i k & hash . t mask
    ~ T {
        : i e ( nurl_atomic_i64_load ( __slot table k ) )
        ? == e 0 { ^ 0 } {}
        : *MetricEntry known # *MetricEntry e
        ? && == . known hash hash ( slice_bytes_eq ( slice_from_vec [u] . known raw ) raw ) { ^ . known series } {}
        = k & + k 1 . t mask
    }
    ^ 0
}

// (With the instrument's `grow` held, as whatever changes a table.)
@ __table_put i table i ent → v {
    : *MetricTable t # *MetricTable table
    : *MetricEntry e # *MetricEntry ent
    : ~ i k & . e hash . t mask
    ~ != 0 ( nurl_atomic_i64_load ( __slot table k ) ) { = k & + k 1 . t mask }
    = . t entries + . t entries 1
    ( nurl_atomic_i64_store ( __slot table k ) ent )
}

@ __remember * MetricImpl p i hash ( Slice u ) raw i series → v {
    : *MetricEntry e # *MetricEntry ( nurl_zalloc Z MetricEntry )
    = . e hash hash
    = . e series series
    = . e raw ( slice_to_vec [u] raw )
    : ~ i table . p table
    : *MetricTable t # *MetricTable table
    ? > * . t entries 2 . t mask {
        : i old table
        = table ( __table_new * 2 + . t mask 1 old )
        : ~ i k 0
        ~ <= k . t mask {
            : i was ( nurl_atomic_i64_load ( __slot old k ) )
            ? != was 0 { ( __table_put table was ) } {}
            = k + k 1
        }
        ( nurl_atomic_i64_store # *u + # i p ( mem_offset_of [MetricImpl] table ) table )
    } {}
    ( __table_put table # i e )
}

: ~ i g_metric_series 0

@ __series_new * MetricImpl p ( Vec u ) attrs → i {
    : *MetricSeries s # *MetricSeries ( nurl_zalloc Z MetricSeries )
    = . s attrs ( vec_clone [u] attrs )
    = . s start_ns ( nurl_realtime_ns )
    = . s number ( nurl_atomic_i64_fetch_add # *u ( mem_addr g_metric_series ) 1 )
    = . s kind . p kind
    = . s exponential . . p plan exponential
    = . s bounds ( vec_clone [f] . . p plan bounds )
    = . s words ? == . p kind METRIC_HISTOGRAM + _METRIC_HISTOGRAM_HEAD + 1 ( vec_len [f] . . p plan bounds ) 2
    ( vec_push [i] . p series # i s )
    ^ # i s
}

@ __series_measured i series → b {
    : ~ i k 0
    ~ < k _METRIC_CELLS {
        ? != 0 ( nurl_atomic_i64_load ( __cell_place series k ) ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

@ __full_word * MetricImpl p → *u { ^ # *u + # i p ( mem_offset_of [MetricImpl] full ) }

// The series for attributes nobody has given in this spelling: one that is
// there, a new one, or, when there are as many as there may be, the one for
// all the rest.
@ _metric_missing * MetricImpl p i hash ( Slice u ) raw → i {
    : ( Vec u ) canonical ( _metric_attrs_canonical raw . . p plan keys )
    : ( Slice u ) name ( slice_from_vec [u] canonical )
    : i name_hash ( hash_untrusted_bytes name )
    // (Whoever sends ever new attributes past the limit holds nobody up.)
    ? != 0 ( nurl_atomic_i64_load ( __full_word p ) ) {
        : i known ? == 0 . name len . p plain ( _metric_find ( _metric_table p ) name_hash name )
        ^ ? != known 0 known . p overflow
    } {}
    ( mutex_lock . p grow )
    : ~ i s ? == 0 . name len . p plain ( _metric_find . p table name_hash name )
    ? == s 0 {
        // (Not counted: the one for the rest, and the one without attributes
        // while nobody measures it.)
        : i there - ( vec_len [i] . p series ) ? ( __series_measured . p plain ) 1 2
        ? < there . . p plan series_max {
            = s ( __series_new p canonical )
            ( __remember p name_hash name s )
        } {
            = s . p overflow
            ( nurl_atomic_i64_store ( __full_word p ) 1 )
        }
    } {}
    // (As many spellings as four times the series, and no more: they come
    // from whoever writes the attributes, or from who sends them.)
    : *MetricTable t # *MetricTable . p table
    ? && && != s . p overflow < . t entries * 4 . . p plan series_max == 0 ( _metric_find . p table hash raw ) {
        ( __remember p hash raw s )
    } {}
    ( mutex_unlock . p grow )
    ^ s
}

inline @ _metric_series_of * MetricImpl p i table ( Slice u ) raw → i {
    ? == . raw len 0 { ^ . p plain } {}
    : i hash ( hash_untrusted_bytes raw )
    : i s ( _metric_find table hash raw )
    ^ ? != s 0 s ( _metric_missing p hash raw )
}

// ── cells ──────────────────────────────────────────────────────────

inline @ __cell_place i series i k → *u { ^ # *u + + series ( mem_offset_of [MetricSeries] c0 ) * k 8 }

// Cells lie in lines of memory of their own.
@ __cell_make i series i k → i {
    : *MetricSeries s # *MetricSeries series
    : i bytes ? . s exponential Z MetricExpo * 8 . s words
    : i raw # i ( nurl_zalloc + bytes 128 )
    : i cell & + raw 63 - 0 64
    ? == . s kind METRIC_HISTOGRAM {
        ? . s exponential { ( metric_expo_init # *MetricExpo cell ) } {
            : *f w # *f cell
            = . w 1 ( _metric_inf )
            = . w 2 - 0.0 ( _metric_inf )
            = . w 3 ( _metric_inf )
            = . w 4 - 0.0 ( _metric_inf )
        }
    } {}
    ? == 0 ( nurl_atomic_i64_cas ( __cell_place series k ) 0 cell ) { ^ cell } {}
    // Another thread of the group was first.
    ? . s exponential { ( metric_expo_done # *MetricExpo cell ) } {}
    ( nurl_free # s raw )
    ^ ( nurl_atomic_i64_load ( __cell_place series k ) )
}

inline @ __cell i series i k → i {
    : i c ( nurl_atomic_i64_load ( __cell_place series k ) )
    ^ ? != c 0 c ( __cell_make series k )
}

inline @ __cell_here i series → i { ^ ( __cell series & ( thread_ordinal ) - _METRIC_CELLS 1 ) }

// For a reader: the address of cell k, 0 where no thread of its group has
// measured, and the word at an address.
@ _metric_cell * MetricSeries s i k → i { ^ ( nurl_atomic_i64_load ( __cell_place # i s k ) ) }

@ _metric_word i at → i { ^ ( nurl_atomic_i64_load # *u at ) }

@ _metric_word_swap i at i x → i { ^ ( nurl_atomic_i64_swap # *u at x ) }

@ _metric_word_swap_f i at f x → f { ^ ( bits_to_f64 ( nurl_atomic_i64_swap # *u at ( f64_to_bits x ) ) ) }

// ── measuring ──────────────────────────────────────────────────────

inline @ _series_add i series i x → v {
    : i c ( __cell_here series )
    ? == x 0 { ( nurl_atomic_i64_store # *u + c 8 1 ) ^ } {}
    : i _was ( nurl_atomic_i64_fetch_add # *u c x )
}

inline @ _series_add_f i series f x → v {
    : i c ( __cell_here series )
    ? == x 0.0 { ( nurl_atomic_i64_store # *u + c 8 1 ) ^ } {}
    ( nurl_atomic_f64_add # *u c x )
}

@ _series_set i series i word → v {
    : i c ( __cell series 0 )
    ( nurl_atomic_i64_store # *u c word )
    ( nurl_atomic_i64_store # *u + c 8 ( nurl_realtime_ns ) )
}

@ _series_record i series f x → v {
    // Not a number, or no finite one: it would spoil the sum for good.
    ? != - x x 0.0 { ^ } {}
    : i c ( __cell_here series )
    ? . # *MetricSeries series exponential { ( metric_expo_record # *MetricExpo c x ) ^ } {}
    // The first bucket whose bound is not below x.
    : ( Vec f ) bounds . # *MetricSeries series bounds
    : *f b ( vec_data [f] bounds )
    : ~ i low 0
    : ~ i high ( vec_len [f] bounds )
    ~ < low high {
        : i mid / + low high 2
        ? < . b mid x { = low + mid 1 } { = high mid }
    }
    : i _was ( nurl_atomic_i64_fetch_add # *u + c * 8 + _METRIC_HISTOGRAM_HEAD low 1 )
    ( nurl_atomic_f64_add # *u c x )
    ( nurl_atomic_f64_min # *u + c 8 x )
    ( nurl_atomic_f64_max # *u + c 16 x )
    ( nurl_atomic_f64_min # *u + c 24 x )
    ( nurl_atomic_f64_max # *u + c 32 x )
}

// ── every instrument of the program ────────────────────────────────

// (Any thread may ask `plan`: see TraceSdk in span_data.nu.)
: MetricRegistry { ( Vec Metric ) all ? ( Arc ( @ MetricPlan Metric ) ) plan }

: MetricHome { ( Locked MetricRegistry ) registry }

// Made as the first instrument is, and kept: every program that speaks HTTP
// has this module. (Slot 16 of the runtime's; stdlib/std/tls_server.nu.)
@ __metrics → ( Locked MetricRegistry ) {
    : *MetricHome there ( shared_published [MetricHome] 16 )
    ? != 0 # i there { ^ ( mem_dup . there registry ) } {}
    : *MetricHome made ( shared_publish_once [MetricHome] 16 ( shared_new [MetricHome] @ MetricHome {
        ( locked_new [MetricRegistry] @ MetricRegistry { ( vec_new [Metric] ) @ ?( Arc ( @ MetricPlan Metric ) ) { F } } )
    } ) )
    ^ ( mem_dup . made registry )
}

@ __plan_none → MetricPlan { ^ @ MetricPlan { F METRIC_SERIES_MAX F ( vec_new [f] ) @ ?( Vec String ) { F } } }

// The instrument with this description, made now or found: the same scope,
// name (in any case), kind, number and unit are the same instrument.
@ metric_make i kind b whole i scope s name s unit s description sink ( Vec f ) bounds ? ( Arc ( @ v MetricObserver ) ) observe → Metric {
    ^ ( locked_apply [MetricRegistry Metric] ( __metrics ) \ inout MetricRegistry r → Metric {
        ~ m . r all { ? ( __same_instrument ( _metric m ) kind whole scope name unit ) { ^ ( mem_dup m ) } {} }
        : Metric made @ Metric { ( shared_new [MetricImpl] @ MetricImpl {
                0 0 kind whole scope ( string_from name ) ( string_from unit ) ( string_from description )
                bounds observe ( nurl_realtime_ns ) ( mutex_new ) ( __plan_none ) ( vec_new [i] ) 0 0 0
            } ) }
        ( vec_push [Metric] . r all ( mem_dup made ) )
        ?? . r plan { T plan → { ( __metric_enable made plan ) } F → {} }
        ^ made
    } )
}

@ __same_instrument * MetricImpl p i kind b whole i scope s name s unit → b {
    ^ && == . p kind kind && == . p whole whole && == . p scope scope
    && != 0 ( nurl_str_eq ( string_data . p unit ) unit )
    ( string_eq ( string_to_lower ( string_clone . p name ) ) ( string_to_lower ( string_from name ) ) )
}

// Every instrument there is, in the order they were made.
@ metric_all → ( Vec Metric ) {
    ^ ( locked_apply [MetricRegistry ( Vec Metric )] ( __metrics ) \ inout MetricRegistry r → ( Vec Metric ) { ^ ( mem_dup . r all ) } )
}

// ── collecting, on ─────────────────────────────────────────────────

: ~ b g_metric_collecting F

// Does anybody keep numbers?
inline @ metric_collecting → b { ^ g_metric_collecting }

// From here on numbers are kept, of the instruments there are and of those to
// come: `how` says how, once for each. The first one that asks decides; F: it
// was not this one.
@ metric_collect_on ( @ MetricPlan Metric ) how → b {
    : ( Arc ( @ MetricPlan Metric ) ) plan ( arc_new [( @ MetricPlan Metric )] how )
    ^ ( locked_apply [MetricRegistry b] ( __metrics ) \ inout MetricRegistry r → b {
        ? ?? . r plan { T _ → T F → F } { ^ F } {}
        = . r plan @ ?( Arc ( @ MetricPlan Metric ) ) { T ( mem_dup plan ) }
        ~ m . r all { ( __metric_enable m plan ) }
        = g_metric_collecting T
        ^ T
    } )
}

// What is kept of an instrument nobody said anything about.
@ metric_plan_default Metric m → MetricPlan {
    : *MetricImpl p ( _metric m )
    ^ @ MetricPlan {
        T METRIC_SERIES_MAX F
        ? | > ( vec_len [f] . p bounds ) 0 != . p kind METRIC_HISTOGRAM ( vec_clone [f] . p bounds ) ( metric_bounds_default )
        @ ?( Vec String ) { F }
    }
}

@ metric_bounds_default → ( Vec f ) {
    : [f d [f | 0.0 5.0 10.0 25.0 50.0 75.0 100.0 250.0 500.0 750.0 1000.0 2500.0 5000.0 7500.0 10000.0]
    : ( Vec f ) out ( vec_new [f] )
    ~ x d { ( vec_push [f] out x ) }
    ^ out
}

@ __metric_enable Metric m ( Arc ( @ MetricPlan Metric ) ) plan → v {
    : *MetricImpl p ( _metric m )
    : ( @ MetricPlan Metric ) how ( arc_get [( @ MetricPlan Metric )] plan )
    : MetricPlan want ( how m )
    : b counted && . want kept ?? . p observe { T _ → F F → T }
    ( mutex_lock . p grow )
    = . p plan want
    ? counted {
        : ( Vec u ) none ( vec_new [u] )
        : ~ OtelAttrs rest ( otel_attrs )
        ( otel_attr_bool rest `otel.metric.overflow` T )
        = . p overflow ( __series_new p . rest bytes )
        ( _metric_word_store # *u + # i p ( mem_offset_of [MetricImpl] plain ) ( __series_new p none ) )
        ( _metric_word_store # *u p ( __table_new 16 0 ) )
    } {}
    ( _metric_word_store ( __planned_word p ) 1 )
    ( mutex_unlock . p grow )
}

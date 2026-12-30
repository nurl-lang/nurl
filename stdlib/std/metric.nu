// stdlib/std/metric.nu — numbers a program keeps of itself: OpenTelemetry's
// metrics API.
//
//   @ make_orders → Metric { ^ ( metric_counter 0 `shop.orders` `{order}` `Orders taken` ) }
//   : Metric g_orders ( make_orders )
//   …
//   ( metric_add g_orders 1 )
//
// A library measures and never chooses where the numbers go. Where a program
// collects none (packages/otel, stdlib/ext/prometheus.nu) a measurement is
// one test.
//
// INSTRUMENTS. Made once, at start; the same one asked for again is the same.
//   ( metric_counter    scope name unit description ) → Metric   what only grows; whole numbers
//   ( metric_counter_f  scope name unit description ) → Metric   …or doubles
//   ( metric_up_down    scope name unit description ) → Metric   what comes and goes
//   ( metric_gauge      scope name unit description ) → Metric   what is, now and then looked at
//   ( metric_histogram  scope name unit description ) → Metric   how values spread
//   ( metric_histogram_with scope name unit description bounds ) …over these buckets
//   `scope`: stdlib/std/otel_scope.nu; 0 is the program itself. `unit` by UCUM:
//   `s`, `By`, `{request}`.
//
// MEASURING
//   ( metric_add m n ) ( metric_add_f m x )     a counter's never less than 0
//   ( metric_set m n ) ( metric_set_f m x )     a gauge
//   ( metric_record m x )                       a histogram
//   …with attributes, which it takes over:
//   ( metric_add_with m n attrs ) ( metric_add_f_with m x attrs )
//   ( metric_set_with m n attrs ) ( metric_set_f_with m x attrs )
//   ( metric_record_with m x attrs )
//   ( metric_on m )                             F: no need to work anything out for it
//
// Each different set of attributes is a series of its own, kept until the
// program ends. So give what has few values: a route, not a path; a status,
// not an id. Past 2000 of them (packages/otel can say another number) the rest
// are counted together, as `otel.metric.overflow`.
//
// ONE SERIES, MANY TIMES. Attributes that are known beforehand are looked up
// once:
//   ( metric_bind m attrs )                     → MetricBound
//   ( metric_bound_add b n ) ( metric_bound_add_f b x )
//   ( metric_bound_set b n ) ( metric_bound_set_f b x ) ( metric_bound_record b x )
//
// WHAT SOMEBODY ELSE COUNTS. A callback is asked each time the numbers are
// collected, on the thread that collects them:
//   ( metric_observe_counter scope name unit description callback ) → Metric
//   ( metric_observe_up_down …  ) ( metric_observe_gauge … )
//   callback: \ MetricObserver o → v { ( metric_observe o n attrs ) }
//   ( metric_observe o n attrs ) ( metric_observe_f o x attrs )
// A counter's and an up-down's callback say the whole sum, not what came on
// top.

$ `stdlib/core/rcbox.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/metric_data.nu`
$ `stdlib/std/otel_attrs.nu`
$ `stdlib/std/thread.nu`

// ── instruments ────────────────────────────────────────────────────

@ __bounds_none → ( Vec f ) { ^ ( vec_new [f] ) }

@ metric_counter i scope s name s unit s description → Metric {
    ^ ( metric_make METRIC_COUNTER T scope name unit description ( __bounds_none ) @ ?( Arc ( @ v MetricObserver ) ) { F } )
}

@ metric_counter_f i scope s name s unit s description → Metric {
    ^ ( metric_make METRIC_COUNTER F scope name unit description ( __bounds_none ) @ ?( Arc ( @ v MetricObserver ) ) { F } )
}

@ metric_up_down i scope s name s unit s description → Metric {
    ^ ( metric_make METRIC_UP_DOWN T scope name unit description ( __bounds_none ) @ ?( Arc ( @ v MetricObserver ) ) { F } )
}

@ metric_gauge i scope s name s unit s description → Metric {
    ^ ( metric_make METRIC_GAUGE F scope name unit description ( __bounds_none ) @ ?( Arc ( @ v MetricObserver ) ) { F } )
}

@ metric_histogram i scope s name s unit s description → Metric {
    ^ ( metric_make METRIC_HISTOGRAM F scope name unit description ( __bounds_none ) @ ?( Arc ( @ v MetricObserver ) ) { F } )
}

// `bounds`: each bucket's upper one, growing.
@ metric_histogram_with i scope s name s unit s description ( Vec f ) bounds → Metric {
    ^ ( metric_make METRIC_HISTOGRAM F scope name unit description ( vec_clone [f] bounds ) @ ?( Arc ( @ v MetricObserver ) ) { F } )
}

@ metric_observe_counter i scope s name s unit s description ( @ v MetricObserver ) callback → Metric {
    ^ ( metric_make METRIC_COUNTER T scope name unit description ( __bounds_none ) @ ?( Arc ( @ v MetricObserver ) ) { T ( arc_new [( @ v MetricObserver )] callback ) } )
}

@ metric_observe_up_down i scope s name s unit s description ( @ v MetricObserver ) callback → Metric {
    ^ ( metric_make METRIC_UP_DOWN T scope name unit description ( __bounds_none ) @ ?( Arc ( @ v MetricObserver ) ) { T ( arc_new [( @ v MetricObserver )] callback ) } )
}

@ metric_observe_gauge i scope s name s unit s description ( @ v MetricObserver ) callback → Metric {
    ^ ( metric_make METRIC_GAUGE F scope name unit description ( __bounds_none ) @ ?( Arc ( @ v MetricObserver ) ) { T ( arc_new [( @ v MetricObserver )] callback ) } )
}

// ── measuring ──────────────────────────────────────────────────────

inline @ metric_on Metric m → b { ^ != 0 ( _metric_plain ( _metric m ) ) }

// The series for `a`, whose buffer goes back to the next collection of
// attributes this thread makes. 0: nobody collects.
@ __with Metric m sink OtelAttrs a → i {
    : *MetricImpl p ( _metric m )
    : i table ( _metric_table p )
    : i s ? == table 0 0 ( _metric_series_of p table ( slice_from_vec [u] . a bytes ) )
    ( _attrs_done a )
    ^ s
}

@ __add * MetricImpl p i series i n → v {
    ? || == series 0 && < n 0 == . p kind METRIC_COUNTER { ^ } {}
    ? . p whole { ( _series_add series n ) } { ( _series_add_f series # f n ) }
}

@ __add_f * MetricImpl p i series f x → v {
    // (…nor what is no number: it would spoil the sum for good. Nor, among
    // whole ones, what no whole number is.)
    ? || || == series 0 != - x x 0.0 && < x 0.0 == . p kind METRIC_COUNTER { ^ } {}
    ? && . p whole || < x -9.0e18 > x 9.0e18 { ^ } {}
    ? . p whole { ( _series_add series # i x ) } { ( _series_add_f series x ) }
}

@ __set * MetricImpl p i series f x i n → v {
    ? == series 0 { ^ } {}
    ( _series_set series ? . p whole n ( f64_to_bits x ) )
}

inline @ metric_add Metric m i n → v {
    : i s ( _metric_plain ( _metric m ) )
    ? != s 0 { ( __add ( _metric m ) s n ) } {}
}

inline @ metric_add_f Metric m f x → v {
    : i s ( _metric_plain ( _metric m ) )
    ? != s 0 { ( __add_f ( _metric m ) s x ) } {}
}

inline @ metric_set Metric m i n → v {
    : i s ( _metric_plain ( _metric m ) )
    ? != s 0 { ( __set ( _metric m ) s # f n n ) } {}
}

inline @ metric_set_f Metric m f x → v {
    : i s ( _metric_plain ( _metric m ) )
    ? != s 0 { ( __set ( _metric m ) s x # i x ) } {}
}

inline @ metric_record Metric m f x → v {
    : i s ( _metric_plain ( _metric m ) )
    ? != s 0 { ( _series_record s x ) } {}
}

@ metric_add_with Metric m i n sink OtelAttrs a → v { ( __add ( _metric m ) ( __with m a ) n ) }

@ metric_add_f_with Metric m f x sink OtelAttrs a → v { ( __add_f ( _metric m ) ( __with m a ) x ) }

@ metric_set_with Metric m i n sink OtelAttrs a → v { ( __set ( _metric m ) ( __with m a ) # f n n ) }

@ metric_set_f_with Metric m f x sink OtelAttrs a → v { ( __set ( _metric m ) ( __with m a ) x # i x ) }

@ metric_record_with Metric m f x sink OtelAttrs a → v {
    : i s ( __with m a )
    ? != s 0 { ( _series_record s x ) } {}
}

// ── one series, many times ─────────────────────────────────────────

// `at`: the series, 0 until it is measured while somebody collects.
: MetricBoundImpl { i at Metric m ( Vec u ) attrs }

: MetricBound { ( Shared MetricBoundImpl ) ctl }

// SAFETY: (of both) `at` is the one word that changes, with atomic instructions,
// and always to the same series; `m` is a Metric and `attrs` stays as made.
unsafe % Send MetricBound {}

// SAFETY: as Send, above.
% Sync MetricBound {}

@ MetricBound_share MetricBound b → MetricBound { ^ @ MetricBound { ( shared_clone [MetricBoundImpl] . b ctl ) } }

@ MetricBound_drop sink MetricBound b → v {}

@ metric_bind Metric m sink OtelAttrs a → MetricBound {
    ^ @ MetricBound { ( shared_new [MetricBoundImpl] @ MetricBoundImpl { 0 ( mem_dup m ) ( vec_clone [u] . a bytes ) } ) }
}

inline @ __bound MetricBound b → *MetricBoundImpl { ^ ( shared_ptr [MetricBoundImpl] . b ctl ) }

inline @ __bound_series * MetricBoundImpl b → i {
    : i at ( _metric_word # i b )
    ^ ? != at 0 at ( __bound_find b )
}

@ __bound_find * MetricBoundImpl b → i {
    : *MetricImpl p ( _metric . b m )
    : i table ( _metric_table p )
    ? == table 0 { ^ 0 } {}
    : i s ( _metric_series_of p table ( slice_from_vec [u] . b attrs ) )
    ( _metric_word_store # *u b s )
    ^ s
}

@ metric_bound_add MetricBound b i n → v { ( __add ( _metric . ( __bound b ) m ) ( __bound_series ( __bound b ) ) n ) }

@ metric_bound_add_f MetricBound b f x → v { ( __add_f ( _metric . ( __bound b ) m ) ( __bound_series ( __bound b ) ) x ) }

@ metric_bound_set MetricBound b i n → v { ( __set ( _metric . ( __bound b ) m ) ( __bound_series ( __bound b ) ) # f n n ) }

@ metric_bound_set_f MetricBound b f x → v { ( __set ( _metric . ( __bound b ) m ) ( __bound_series ( __bound b ) ) x # i x ) }

@ metric_bound_record MetricBound b f x → v {
    : i s ( __bound_series ( __bound b ) )
    ? != s 0 { ( _series_record s x ) } {}
}

// ── what a callback says ───────────────────────────────────────────

@ metric_observe MetricObserver o i n sink OtelAttrs a → v { ( __seen o n # f n a ) }

@ metric_observe_f MetricObserver o f x sink OtelAttrs a → v { ( __seen o # i x x a ) }

@ __seen MetricObserver o i n f x sink OtelAttrs a → v {
    ( vec_push [MetricSeen] ( _metric_seen o ) @ MetricSeen { ( vec_clone [u] . a bytes ) n x } )
    ( _attrs_done a )
}

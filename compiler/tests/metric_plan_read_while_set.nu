// metric_plan_read_while_set.nu — a program asks instruments for their buckets
// on one thread while another turns collecting on: what it reads is no plan or
// the whole of one, never the one that is just being replaced.

$ `stdlib/core/vec.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/metric.nu`
$ `stdlib/std/metric_read.nu`
$ `stdlib/std/thread.nu`

@ instruments → ( Vec Metric ) {
    : ( Vec Metric ) all ( vec_new [Metric] )
    : ~ i k 0
    ~ < k 400 {
        : String name ( string_from ( nurl_str_cat `size.` ( nurl_str_int k ) ) )
        ( vec_push [Metric] all ( metric_histogram 0 ( string_data name ) `By` `` ) )
        = k + k 1
    }
    ^ all
}

@ ask → i {
    : ( Vec Metric ) all ( metric_all )
    : MetricReader r ( metric_reader F F )
    : ~ i seen 0
    : ~ i rounds 0
    ~ && == seen 0 < rounds 100000 {
        : ( Vec MetricShot ) _shots ( metric_read r )
        = seen 1
        ~ m all { ? || == 0 ( vec_len [f] ( metric_bounds m ) ) ( metric_is_exponential m ) { = seen 0 } {} }
        = rounds + rounds 1
    }
    ^ + seen ( vec_len [MetricShot] ( metric_read r ) )
}

@ ask_apart ( Channel i ) said → v {
    ?? ( thread_spawn \ → v { : b _s ( chan_send [i] said ( ask ) ) } ) {
        T t → { ( thread_detach t ) }
        F _ → { ( nurl_println `no thread` ) }
    }
}

@ main → i {
    : ( Vec Metric ) all ( instruments )
    : ( Channel i ) said ( chan_new [i] )
    ( ask_apart said )
    ( ask_apart said )
    ( nurl_println ? ( metric_collect_on \ Metric m → MetricPlan { ^ ( metric_plan_default m ) } ) `on` `was on` )
    : ~ i k 0
    ~ < k 2 {
        ( nurl_println ?? ( chan_recv [i] said ) { T n → ( nurl_str_int n ) F → `nothing` } )
        = k + k 1
    }
    ( nurl_println ( nurl_str_int ( vec_len [Metric] all ) ) )
    ^ 0
}

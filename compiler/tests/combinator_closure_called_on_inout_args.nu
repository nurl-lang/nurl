// A closure a combinator hands back (one of its own literals, `retclom`)
// is followed to that literal: a call through it is a call of what the
// literal may run, so the caller's summary says its `inout` state keeps no
// view of the `Vec` handed beside it (`vholds=:`, core_ir.sh asks it).
// Before, a call's result was a closure nobody here follows (`*`), and the
// caller took every argument to keep a view of every other (AGORA-1334).
$ `stdlib/core/vec.nu`

: St { s text i pos }

@ wrap ( @ i inout St ( Vec i ) ) f → ( @ i inout St ( Vec i ) ) {
    ^ \ inout St p ( Vec i ) a → i { ^ ( f p a ) }
}

@ run inout St ps ( Vec i ) ar → i {
    : ( @ i inout St ( Vec i ) ) g ( wrap \ inout St p ( Vec i ) a → i { ( vec_push [i] a . p pos ) ^ ( vec_len [i] a ) } )
    ^ ( g ps ar )
}

@ main → i {
    : ~ St ps @ St { `abc` 7 }
    : ( Vec i ) ar ( vec_new [i] )
    : i n ( run ps ar )
    ( nurl_print ( nurl_str_int + n ( vec_at [i] ar 0 ) ) )
    ( nurl_print `\n` )
    ^ 0
}

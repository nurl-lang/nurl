// Two calls through closure values in one statement, the closure nobody follows second.
// `g` is a closure nobody here follows (`pick` hands back one of two), so
// a call through it is taken to keep a view of every other argument; `g0`'s
// literal keeps none. The answer is `run`'s `vholds=:0>1` whatever the
// order (core_ir.sh asks both). Before, the second call's pending rows were
// glued onto the first call's last word and read a word out of step, and
// the answer depended on the order (AGORA-1336).
$ `stdlib/core/vec.nu`

: St { s text i pos }

@ wrap ( @ i inout St ( Vec i ) ) f → ( @ i inout St ( Vec i ) ) {
    ^ \ inout St p ( Vec i ) a → i { ^ ( f p a ) }
}

@ pick i a i b → ( @ i inout St ( Vec i ) ) {
    ? > a b { ^ \ inout St p ( Vec i ) v → i { ^ ( vec_len [i] v ) } } {}
    ^ \ inout St p ( Vec i ) v → i { ^ . p pos }
}

@ run inout St ps ( Vec i ) ar → i {
    : ( @ i inout St ( Vec i ) ) g0 ( wrap \ inout St p ( Vec i ) a → i { ^ ( vec_len [i] a ) } )
    : ( @ i inout St ( Vec i ) ) g ( pick b : 2 a : 1 )
    ^ + ( g0 ps ar ) ( g ps ar )
}

@ main → i {
    : ~ St ps @ St { `abc` 7 }
    : ( Vec i ) ar ( vec_new [i] )
    ( vec_push [i] ar 5 )
    ( nurl_print ( nurl_str_int ( run ps ar ) ) )
    ( nurl_print `\n` )
    ^ 0
}

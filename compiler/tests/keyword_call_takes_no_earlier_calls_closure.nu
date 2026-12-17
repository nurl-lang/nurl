// A keyword call compiles on its own path, which does not follow the
// closures its callee hands back (`retclom`): its result stays a closure
// nobody here follows (`*`), so a call through it is taken to keep a view
// of every other argument (`vholds=:0>1`, core_ir.sh asks it). It must not
// take on the closures of the call compiled just before it — there `wrap`'s
// literal, which keeps none (AGORA-1334).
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
    : i x ( g0 ps ar )
    ^ + x ( g ps ar )
}

@ main → i {
    : ~ St ps @ St { `abc` 7 }
    : ( Vec i ) ar ( vec_new [i] )
    ( vec_push [i] ar 5 )
    ( nurl_print ( nurl_str_int ( run ps ar ) ) )
    ( nurl_print `\n` )
    ^ 0
}

// `( mem_take x )`, x read out of a struct's field, leaves the field empty,
// whatever its type: an option or a result whose value has a destructor and
// no pointer to know it by, and a closure (AGORA-1391). Each destructor runs
// once.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`

: E { i n }

% Drop E { @ drop E e → v { ( nurl_print `drop ` ) ( nurl_println_int . e n ) } }

: RO { ? E r i k }
: RR { ! i E r i k }
: RC { ( @ i ) r i k }

unsafe @ option → v {
    : ~ RO x @ RO { @ ?E { T @ E { 1 } } 0 }
    : ?E old . x r
    ( mem_take old )
    = . x r @ ?E { T @ E { 2 } }
    ( nurl_println `option` )
}

unsafe @ result ( Vec RR ) rs → v {
    : *RR p ( vec_data [RR] rs )
    : ~ RR item . p 0
    : !i E old . item r
    ( mem_take old )
    = . item r @ !i E { T 7 }
    = . p 0 item
    ( nurl_println `result` )
}

// (x was given another value since: the field keeps its own.)
unsafe @ another → v {
    : ~ RO x @ RO { @ ?E { T @ E { 4 } } 0 }
    : ~ ? E old . x r
    = old @ ?E { T @ E { 5 } }
    ( mem_take old )
    ( nurl_println `another` )
}

@ len_of sink String s → ( @ i ) { ^ \ → i { ^ ( string_len s ) } }

unsafe @ closure → v {
    : ~ RC x @ RC { ( len_of ( string_from `a text that is long enough` ) ) 0 }
    : ( @ i ) old . x r
    ( mem_take old )
    = . x r \ → i { ^ 2 }
    : ( @ i ) now . x r
    ( nurl_println_int + ( old ) ( now ) )
}

@ main → i {
    ( option )
    : ( Vec RR ) rs ( vec_new [RR] )
    ( vec_push [RR] rs @ RR { @ !i E { F @ E { 3 } } 1 } )
    ( result rs )
    ( another )
    ( closure )
    ^ 0
}

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: P { ( Vec s ) v i n }
: O { P p i n }

@ mk → P { : ~ ( Vec s ) v ( vec_new [s] ) ( vec_push [s] v `one` ) ( vec_push [s] v `two` ) ^ @ P { v 1 } }

@ show P x → v { ( nurl_println ( vec_at [s] . x v 0 ) ) }

@ showv ( Vec s ) x → v { ( nurl_println ( vec_at [s] x 0 ) ) }

@ f → v {
    : ~ O o @ O { ( mk ) 1 }
    : ~ P k . o p
    : ~ P y . o p
    = . o p ( mk )
    { : String loc ( string_from `a text that ends with the block, long` ) ( vec_set [s] . k v 0 ( string_data loc ) ) }
    ( show y )
}

@ main → i { ( f ) ^ 0 }

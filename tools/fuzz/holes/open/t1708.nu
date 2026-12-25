$ `stdlib/core/vec.nu`

: P { ( Vec i ) a ( Vec i ) b }

@ mk → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 1 ) ^ v }

@ f P x ( Vec i ) p → P { ^ @ P { . x a p } }

@ show P r → v { ( nurl_println_int + ( vec_len [i] . r a ) ( vec_len [i] . r b ) ) }

@ main → i { : P x @ P { ( mk ) ( mk ) } ( show ( f x ( mk ) ) ) ( show x ) ^ 0 }

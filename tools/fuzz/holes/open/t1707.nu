$ `stdlib/core/vec.nu`

: | E { Two ( Vec i ) ( Vec i ) None }

@ mk → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 1 ) ^ v }

@ id ( Vec i ) a → ( Vec i ) { ^ a }

@ f ( Vec i ) p → E { ^ @ E { Two ( id p ) ( mk ) } }

@ main → i { : ( Vec i ) p ( mk ) ?? ( f p ) { Two a b → { ( nurl_println_int + ( vec_len [i] a ) ( vec_len [i] b ) ) } None → {} } ( nurl_println_int ( vec_len [i] p ) ) ^ 0 }

// AGORA-1644: `kept` is an unsafe function that keeps the raw text it is handed,
// so it is neither translated nor assumed, and has no term.
$ `stdlib/core/vec.nu`

: Keep { s t i n }

unsafe @ kept ( Vec Keep ) v s t → v { ( nurl_eprint `k` ) ( vec_push [Keep] v @ Keep { t 1 } ) }

@ total ( Vec i ) v → i { : ~ i sum 0 ~ x v { = sum + sum x } ^ sum }

@ main → i { : ( Vec Keep ) k ( vec_new [Keep] ) ( kept k `a` ) : ( Vec i ) v ( vec_new [i] ) ^ + ( total v ) ( vec_len [Keep] k ) }

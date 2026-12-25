// result_that_lends_a_temporary_and_a_named_value_handed_on_runs_clean: `( show ( f x ( mk ) ) )`, f handing back `@ P { . x a p }`: the caller copies the result before the temporary ends, and nobody released the copy. The same matched on the spot, and with a temporary only.
// The copy goes when the call it was handed to is done.
// map: §7.6 | A2 | runs-clean | - | AGORA-1708
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: P { ( Vec i ) a ( Vec i ) b }

@ mk → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 1 ) ^ v }

@ f P x ( Vec i ) p → P { ^ @ P { . x a p } }

@ second P x ( Vec i ) p → P { : ( Vec i ) q p ^ @ P { . x a q } }

@ opt P x ( Vec i ) p → ?P { ^ @ ?P { T @ P { . x a p } } }

@ res P x ( Vec i ) p → !P i { ^ @ !P i { T @ P { p . x b } } }

@ both ( Vec i ) p ( Vec i ) q → P { ^ @ P { p q } }

@ pick b c ( Vec i ) a ( Vec i ) b → ( Vec i ) { ? c { ^ a } {} ^ b }

@ show P r → v { ( nurl_println_int + ( vec_len [i] . r a ) ( vec_len [i] . r b ) ) }

@ main → i {
    : P x @ P { ( mk ) ( mk ) }
    ( show ( f x ( mk ) ) )
    ( show ( second x ( mk ) ) )
    ( show ( both . x a ( mk ) ) )
    ( show ( both ( mk ) ( mk ) ) )
    ( nurl_println_int ( vec_len [i] ( pick T . x a ( mk ) ) ) )
    ( nurl_println_int ( vec_len [i] ( pick F . x a ( mk ) ) ) )
    ?? ( opt x ( mk ) ) { T r → { ( show r ) } F → {} }
    ?? ( res x ( mk ) ) { T r → { ( show r ) } F _ → {} }
    ( show x )
    ^ 0
}

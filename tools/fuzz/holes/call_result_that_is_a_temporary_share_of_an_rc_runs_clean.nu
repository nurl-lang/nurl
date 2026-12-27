// call_result_that_is_a_temporary_share_of_an_rc_runs_clean: a call hands back a temporary share of an Rc, and the destructor of the other argument panics.
// Closed: the count went down twice, and the owner's value was freed under it.
// map: §7.2 | A2 | runs-clean | - | the journal of a call's temporaries is settled before the first of them is released: a share handed back is counted once
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/panic.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_panic `in the destructor` ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

: B { String t i z }

@ second H a ( Rc B ) b → ( Rc B ) { ^ b }

@ main → i {
    : ( Rc B ) keep ( rc_new [B] @ B { ( string_from `another text long enough for the heap` ) 7 } )
    ?? ( recover \ → v { : ( Rc B ) r ( second ( mk 1 ) ( rc_clone [B] keep ) ) ( nurl_println_int . ( rc_get [B] r ) z ) } ) { T u → {} F e → { ( nurl_println `caught` ) } }
    ( nurl_print `strong=` ) ( nurl_println_int ( rc_strong [B] keep ) )
    ( nurl_println ( string_data . ( rc_get [B] keep ) t ) )
    ^ 0
}

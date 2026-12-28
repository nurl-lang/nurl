// `= c ( f c … )`, `c` an `inout` parameter of a type with no copy: the place keeps its
// value on the runs that hand it back, and its old one is released on those that make a
// new one (AGORA-1919). A struct with a `% Drop`, one that holds such a struct, an enum.
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: H { String s i n }

% Drop H { @ drop H x → v { ( nurl_print `[drop ` ) ( nurl_print ( nurl_str_int . x n ) ) ( nurl_print `]` ) } }

: N { H h i k }

: | E { A H B i }

@ mkh i n → H { ^ @ H { ( string_from `a text long enough for the heap` ) n } }

@ id [T] T x → T { ^ x }

@ maybe_h H x i n → H { ^ ? > n 5 x ( mkh + 70 n ) }

@ maybe_n N x i n → N { ^ ? > n 5 x @ N { ( mkh + 70 n ) n } }

@ maybe_e E x i n → E { ^ ? > n 5 x @ E { A ( mkh + 70 n ) } }

@ later H x i n → H { ? == n 3 { ( panic `no` ) } {} ^ ? > n 5 x ( mkh + 70 n ) }

@ num E x → i { ^ ?? x { A h → . h n B i → i } }

@ run_h inout H c i n → v { = c ( id [H] c ) = c ( maybe_h c n ) = c ( id [H] ( id [H] c ) ) }

@ run_n inout N c i n → v { = c ( id [N] c ) = c ( maybe_n c n ) }

@ run_e inout E c i n → v { = c ( id [E] c ) = c ( maybe_e c n ) }

@ run_loop inout H c → v { : ~ i k 0 ~ < k 8 { = c ( maybe_h c k ) = k + k 1 } }

@ run_panic inout H c i n → v { = c ( later c n ) }

@ main → i {
    : ~ H h ( mkh 1 )
    ( run_h h 9 ) ( nurl_println_int . h n )
    ( run_h h 2 ) ( nurl_println_int . h n )
    ( run_loop h ) ( nurl_println_int . h n )
    ?? ( recover \ → v { ( run_panic h 3 ) } ) { T _ → {} F e → ( nurl_println `caught` ) }
    ( nurl_println_int . h n )
    : ~ N m @ N { ( mkh 10 ) 1 }
    ( run_n m 9 ) ( nurl_println_int . . m h n )
    ( run_n m 2 ) ( nurl_println_int . . m h n )
    : ~ E e @ E { A ( mkh 20 ) }
    ( run_e e 9 ) ( nurl_println_int ( num e ) )
    ( run_e e 2 ) ( nurl_println_int ( num e ) )
    ^ 0
}

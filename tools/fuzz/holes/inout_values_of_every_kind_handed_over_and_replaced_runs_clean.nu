// inout_values_of_every_kind_handed_over_and_replaced_runs_clean: `( eat z )  = z …` for an `inout` option, result, enum, slice, struct and String: on every path, on one, before a caught panic, and pushed into a Vec
// Closed (AGORA-1525): the caller's place is emptied for an option, a result and a slice too (`__place_empties`), where the call reads it (AGORA-1290's put-off load), and the caller goes on dropping its binding.
// main 949df9abd refused this program for its later reads of the binding; without them the store that follows released the option's old value again; a caller took a value handed over on one path for moved, and nobody released it; `( vec_push w z )` pushed the emptied value.
// map: §7.6 | A1 | runs-clean | - | AGORA-1525: an `inout` option, result or slice handed whole to a taker, and any `inout` value pushed into a Vec, then given a new value
// check: default-build (a stop at run time is an exit of 134)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/result.nu`
$ `stdlib/std/panic.nu`

: P { String s i n }
: D { String s i n }

% Drop D { @ drop sink D d → v { ( nurl_println_int . d n ) } }

@ st i n → String { ^ ( string_from ( nurl_str_cat `a string of its own, number ` ( nurl_str_int n ) ) ) }

@ op i n → ?P { ^ @ ?P { T @ P { ( st n ) n } } }

@ re i n → !i String { ^ @ !i String { F ( st n ) } }

@ od i n → ?D { ^ @ ?D { T @ D { ( st n ) n } } }

@ sl i n → [String { ^ [String | ( st n ) ( st n )] }

@ eat_op sink ? P a → i { ^ ?? a { T p → + ( string_len . p s ) . p n F → 0 } }
@ eat_re sink ! i String a → i { ^ ?? a { T n → n F e → ( string_len e ) } }
@ eat_od sink ? D a → i { ^ ?? a { T d → . d n F → 0 } }
@ eat_sl sink [String a → i { ^ ( string_len . a 1 ) }

@ option inout ? P z b c → i {
    : ~ i n ( eat_op z )
    = z ( op 2 )
    ? c { = n + n ( eat_op z ) } {}
    ^ n
}
@ result inout ! i String z b c → i {
    ? c { ^ ( eat_re z ) } {}
    : i n ( eat_re z )
    = z ( re 3 )
    ^ n
}
@ dropped inout ? D z b c → i {
    ? c { : i n ( eat_od z ) = z ( od 5 ) ^ n } {}
    ^ 0
}
@ slice inout [String z → i {
    : i n ( eat_sl z )
    = z ( sl 100 )
    ^ + n ( string_len . z 0 )
}
@ stops inout ? P z → i {
    : i n ( eat_op z )
    ? > n 0 { ( nurl_panic `stopped` ) } {}
    = z ( op 4 )
    ^ n
}
@ pushed inout String z inout ? P y → i {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v z )
    = z ( st 7 )
    : ( Vec ? P ) w ( vec_new [? P] )
    ( vec_push [? P] w y )
    = y ( op 8 )
    ^ + ( string_len ( vec_at [String] v 0 ) ) ( eat_op ( vec_at [? P] w 0 ) )
}

@ main → i {
    : ~ ? P a ( op 1 )
    : ~ ? P a2 ( op 1 )
    ( nurl_println_int + ( option a T ) ( option a2 F ) )
    : ~ ! i String b ( re 1 )
    ( nurl_println_int + ( result b F ) 1 )
    = b ( re 2 )
    ( nurl_println_int ( result b T ) )
    : ~ ? D c ( od 6 )
    ( nurl_println_int + ( dropped c F ) ( dropped c T ) )
    : ~ [String d ( sl 1 )
    ( nurl_println_int + ( slice d ) ( string_len . d 1 ) )
    : ~ ? P e ( op 1 )
    ?? ( recover \ → v { ( nurl_println_int ( stops e ) ) } ) { T _ → {} F _ → ( nurl_println `stopped` ) }
    = e ( op 11 )
    : ~ String f ( st 1 )
    ( nurl_println_int + ( pushed f e ) ( string_len f ) )
    ^ 0
}

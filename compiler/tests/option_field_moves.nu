// option_field_moves.nu — an option or a result that owns something, held in
// a struct's field, moves as a String field does (AGORA-1446): handed to a
// `sink`, matched, read by position, bound or returned, it leaves the struct,
// and the struct's own drop skips it. The payload was handed on while the
// struct still dropped it: a use after free in safe code, on every route
// below. compiler/tests/run_san_tests.sh runs this file under
// AddressSanitizer and LeakSanitizer; the printed lengths alone would not
// tell.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Q { ? String o i n }

: R { ! String String o i n }

: P { String a i n }

: S { ? P o i n }

: W { Q q i i }

@ mks i n → String {
    : ~ String v ( string_from `payload long enough for the heap ` )
    ( string_push_int v n )
    ^ v
}

@ mko i n → ?String { ^ @ ?String { T ( mks n ) } }

@ mkq i n → Q { ^ @ Q { ( mko n ) n } }

@ mkr i n → R {
    ? > n 100 { ^ @ R { @ !String String { F ( mks n ) } n } } {}
    ^ @ R { @ !String String { T ( mks n ) } n }
}

@ eat sink String x → i { ^ ( string_len x ) }

@ eato sink ? String o → i { ^ ?? o { T x → ( string_len x ) F → 0 } }

@ eatr sink ! String String o → i { ^ ?? o { T x → ( string_len x ) F y → + 1000 ( string_len y ) } }

@ rd ? String o → i { ^ ?? o { T x → ( string_len x ) F → 0 } }

// Read by position, out of a binding and out of a call's result.
@ pos_ret i n → String { : ?String r ( mko n ) ^ . r 1 }

@ pos_bind i n → String { : ?String r ( mko n ) : String x . r 1 ^ x }

@ pos_assign i n → String { : ?String r ( mko n ) : ~ String x ( string_new ) = x . r 1 ^ x }

@ pos_call i n → String { ^ . ( mko n ) 1 }

@ pos_field i n → String { : Q r ( mkq n ) ^ . . r o 1 }

@ pos_err i n → String { : R r ( mkr + n 100 ) ^ . . r o 2 }

// The field handed on whole.
@ whole_sink i n → i { : Q r ( mkq n ) ^ ( eato . r o ) }

@ whole_result i n → i { : R r ( mkr n ) ^ ( eatr . r o ) }

@ whole_nested i n → i { : W r @ W { ( mkq n ) n } ^ ( eato . . r q o ) }

@ whole_param sink Q r → i { ^ ( eato . r o ) }

// The payload taken in a match.
@ arm_sink i n → i { : Q r ( mkq n ) ^ ?? . r o { T x → ( eat x ) F → 0 } }

@ arm_ret i n → String { : Q r ( mkq n ) ^ ?? . r o { T x → x F → ( string_new ) } }

@ arm_param sink Q r → String { ^ ?? . r o { T x → x F → ( string_new ) } }

@ arm_field i n → String { : S r @ S { @ ?P { T @ P { ( mks n ) n } } n } ^ ?? . r o { T x → . x a F → ( string_new ) } }

@ arm_result i n → i { : R r ( mkr n ) ^ ?? . r o { T x → ( eat x ) F y → + 1000 ( eat y ) } }

// An inner binding of the payload's name is another value: the field stays.
@ arm_shadowed i n → i {
    : Q r ( mkq n )
    : i k ?? . r o { T x → { : String x ( mks + n 100 ) ( eat x ) } F → 0 }
    ^ + k ( rd . r o )
}

// Out of a loop's own struct, into a binding that outlives it.
@ arm_out i n → String {
    : ~ String out ( string_new )
    : ~ i k 0
    ~ < k n { : Q r ( mkq k ) ?? . r o { T x → { = out x } F → {} } = k + k 1 }
    ^ out
}

// Through a binding of the field, and one the field was replaced under.
@ view_arm i n → i { : Q r ( mkq n ) : ?String o . r o ^ ?? o { T x → ( eat x ) F → 0 } }

@ view_replaced i n → i {
    : ~ Q r ( mkq n )
    : ?String o . r o
    = . r o ( mko + n 100 )
    ^ + ( eato o ) ( rd . r o )
}

@ view_replaced_arm i n → i {
    : ~ Q r ( mkq n )
    : ?String o . r o
    = . r o ( mko + n 100 )
    : i k ?? o { T x → ( eat x ) F → 0 }
    ^ + k ( rd . r o )
}

@ view_assigned i n b c → i {
    : Q r ( mkq n )
    : ~ ? String o . r o
    ? c { = o ( mko + n 100 ) } {}
    ^ ( eato o )
}

// A String field's `: ~` binding given another value: what the field still
// holds is the struct's.
@ text_assigned i n b c → i {
    : P r @ P { ( mks n ) n }
    : ~ String x . r a
    ? c { = x ( mks + n 100 ) } {}
    ^ ( eat x )
}

// A literal passed as an argument, whose field a call or a field gave.
@ look Q q → i { ^ + . q n ( rd . q o ) }

@ lit_call i n → i { ^ ( look @ Q { ( mko n ) n } ) }

@ lit_field i n → i { : Q r ( mkq n ) ^ ( look @ Q { . r o n } ) }

@ show String x → v { ( nurl_println ( string_data x ) ) }

@ main → i {
    ( show ( pos_ret 1 ) )
    ( show ( pos_bind 2 ) )
    ( show ( pos_assign 3 ) )
    ( show ( pos_call 4 ) )
    ( show ( pos_field 5 ) )
    ( show ( pos_err 6 ) )
    ( nurl_println_int ( whole_sink 1 ) )
    ( nurl_println_int ( whole_result 1 ) )
    ( nurl_println_int ( whole_result 101 ) )
    ( nurl_println_int ( whole_nested 1 ) )
    ( nurl_println_int ( whole_param ( mkq 1 ) ) )
    ( nurl_println_int ( arm_sink 1 ) )
    ( show ( arm_ret 7 ) )
    ( show ( arm_param ( mkq 8 ) ) )
    ( show ( arm_field 9 ) )
    ( nurl_println_int ( arm_result 1 ) )
    ( nurl_println_int ( arm_result 101 ) )
    ( nurl_println_int ( arm_shadowed 1 ) )
    ( show ( arm_out 3 ) )
    ( nurl_println_int ( view_arm 1 ) )
    ( nurl_println_int ( view_replaced 1 ) )
    ( nurl_println_int ( view_replaced_arm 1 ) )
    ( nurl_println_int ( view_assigned 1 F ) )
    ( nurl_println_int ( view_assigned 1 T ) )
    ( nurl_println_int ( lit_call 1 ) )
    ( nurl_println_int ( lit_field 1 ) )
    ( nurl_println_int ( text_assigned 1 F ) )
    ( nurl_println_int ( text_assigned 1 T ) )
    ^ 0
}

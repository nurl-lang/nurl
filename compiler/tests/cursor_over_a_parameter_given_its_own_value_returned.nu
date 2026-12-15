// cursor_over_a_parameter_given_its_own_value_returned.nu — a `: ~` binding
// of a parameter, given a value of its own on some path and handed back.
//
// `: ~ String x p  ? c { = x ( string_from … ) } {}  ^ x`: its drop flag
// says per run whether the value handed back is the function's own (the
// fresh String) or the caller's (`p`). The answer was "lent" on every run,
// so the fresh String went to the caller as a borrow and no one released
// it (AGORA-1291). The function answers per call by that flag now; the
// caller releases the fresh one and never the argument.

$ `stdlib/core/string.nu`

& `libc` @ nurl_alloc_count → i

& `libc` @ nurl_free_count → i

unsafe @ live → i { ^ - ( nurl_alloc_count ) ( nurl_free_count ) }

@ pick String p b c → String {
    : ~ String x p
    ? c { = x ( string_from `fresh` ) } {}
    ^ x
}

@ main → i {
    : String a ( string_from `xx` )
    : i l0 ( live )
    : ~ i acc 0
    : ~ i k 0
    ~ < k 10 {
        : String r ( pick a == 0 % k 2 )
        = acc + acc ( string_len r )
        = k + k 1
    }
    ( nurl_print_int acc ) ( nurl_print `\n` )
    ( nurl_print `live: ` ) ( nurl_print_int - ( live ) l0 ) ( nurl_print `\n` )
    ( nurl_print ( string_data a ) ) ( nurl_print `\n` )
    ^ 0
}

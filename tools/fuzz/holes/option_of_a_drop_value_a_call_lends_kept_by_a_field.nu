// option_of_a_drop_value_a_call_lends_kept_by_a_field: a field read out of what a call only
// lends is still the lender's. Kept by a struct it would be released by both,
// and it cannot be copied.
// map: §2.2 | A3 | rejected | - | a field read out of a lend is the lender's: no keeper without a copy
$ `stdlib/core/string.nu`

: Res { i n }

% Drop Res { @ drop Res r → v { ( nurl_println_int . r n ) } }

: Held { ? Res f i k }

@ peek ?? Res x → ?? Res { ^ x }

@ main → i {
    : ?? Res o @ ?? Res { T @ ?Res { T @ Res { 7 } } }
    : ~ Held h @ Held { @ ?Res { F } 1 }
    = . h f . ( peek o ) 1
    ^ 0
}

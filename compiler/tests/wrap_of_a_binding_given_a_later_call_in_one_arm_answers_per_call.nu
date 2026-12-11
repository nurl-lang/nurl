// wrap_of_a_binding_given_a_later_call_in_one_arm_answers_per_call.nu — a
// `: ~` binding bound from one call and given, in one arm only, a binding
// bound from another call names both calls past the arm (AGORA-1197
// review). `either_b`, compiled after `wb`, hands back its argument on
// some calls, so `wb`'s wrap of `r` answers per call: where `r` holds the
// caller's value it hands it back lent, with no copy. Had the arm's record
// of `r`'s calls ended with the arm, `r` would name `bigint_clone` alone,
// `wb` would answer "owned" and copy the caller's value on every lending
// call: `copies` counts that difference. Every outcome runs clean under
// the sanitizer.

$ `stdlib/std/bigint.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/bench.nu`

@ wb BigInt a i c i d → ?BigInt {
    : ~ BigInt r ( bigint_clone a )
    : BigInt s ( either_b a c )
    ? == d 1 { = r s } {}
    ^ @ ?BigInt { T r }
}

@ pick_b BigInt a → BigInt { ^ a }

@ either_b BigInt a i c → BigInt {
    ? == c 0 { ^ ( bigint_from_i 123456789 ) } {}
    ^ ( pick_b a )
}

// Allocations of one call of wb (std/bench's counter).
@ allocs_of BigInt a i c i d → i {
    : BenchResult r ( bench_run `wb` 1 \ → v { : ?BigInt u ( wb a c d ) ?? u { T x → {} F → {} } } )
    ^ ( bench_result_allocs_per_op r )
}

@ main → i {
    : BigInt keep ( bigint_from_i 987654321 )
    : ~ i m 0
    ~ < m 4 {
        : ?BigInt u ( wb keep & m 1 & >> m 1 1 )
        ?? u { T x → ( nurl_println ( string_data ( bigint_to_string x ) ) ) F → {} }
        = m + m 1
    }
    : i kept ( allocs_of keep 1 0 )
    : i given ( allocs_of keep 1 1 )
    ( nurl_println ( nurl_str_cat `copies: ` ( nurl_str_int - given kept ) ) )
    ( nurl_println ( string_data ( bigint_to_string keep ) ) )
    ^ 0
}

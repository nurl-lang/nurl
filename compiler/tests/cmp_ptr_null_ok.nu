// cmp_ptr_null_ok.nu — the null-check shapes the operand check must
// keep accepting.
//
// The negative control for should_fail_cmp_ptr_int: extending the
// pointer/scalar check to ordering comparisons must not touch equality,
// which is how a null check is written, nor the ordering of two typed
// pointers, which compares two addresses. (Two `s` have none:
// diag_text_order.nu.)
//
// Expected output:
//   null checks ok

unsafe @ span * u from * u to → i {
    : ~ i n 0
    ? < from to { = n + n 1 } {}
    ? > to from { = n + n 1 } {}
    ? <= from from { = n + n 1 } {}
    ? >= to from { = n + n 1 } {}
    ^ n
}

unsafe @ ordered s p → i { ^ ( span # *u p # *u + # i p 1 ) }

@ main → i {
    : s p `x`
    : s q `y`
    : ~ i hits 0
    ? == p 0 { = hits + hits 1 } {}
    ? != p 0 { = hits + hits 1 } {}
    ? != p q { = hits + hits 1 } {}
    ( nurl_print `null checks ok\n` )
    ^ 0
}

// cmp_ptr_null_ok.nu — the null-check shapes the operand check must
// keep accepting.
//
// The negative control for should_fail_cmp_ptr_int: extending the
// pointer/scalar check to ordering comparisons must not touch equality,
// which is how a null check is written. Two strings are ordered by
// address only when both are converted with '# i' — '< p q' on two
// strings is refused (diag_string_order_string).
//
// Expected output:
//   null checks ok

@ main → i {
    : s p `x`
    : s q `y`
    : ~ i hits 0
    ? == p 0 { = hits + hits 1 } {}
    ? != p 0 { = hits + hits 1 } {}
    ? < # i p # i q { = hits + hits 1 } {}
    ? > # i p # i q { = hits + hits 1 } {}
    ( nurl_print `null checks ok\n` )
    ^ 0
}

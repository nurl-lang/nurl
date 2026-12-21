// diag_unknown_fn_nurl_prefix.nu — 'println' without the 'nurl_' prefix.
// The diagnostic names 'nurl_println', not the C near-miss 'printf'.
@ main → i {
    ( println `x` )
    ^ 0
}

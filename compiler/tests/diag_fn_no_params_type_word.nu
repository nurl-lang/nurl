// diag_fn_no_params_type_word.nu — '@ main v → v': a lone type word where
// a function with no parameters has nothing. The diagnostic shows
// '@ main → v'.
@ main v → v {
    ( nurl_println `x` )
}

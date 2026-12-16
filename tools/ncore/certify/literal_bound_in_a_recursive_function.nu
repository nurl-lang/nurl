// AGORA-1296: a recursive function that binds a literal. Its statement by
// induction on the fuel carries the store's block premises (hsb, hids),
// and its own call is taken by call_step_s, which proves them over the
// store after the literal.

$ `stdlib/core/string.nu`

@ rl i n → i {
    : s a `ab`
    ? <= n 0 { ^ 0 } {}
    ^ + ( nurl_str_len a ) ( rl - n 1 )
}

@ main → i { ^ ( rl 3 ) }

// AGORA-1296: a recursive function that binds a literal in a branch, then
// calls itself after the branch has swept it. The frame of the panic case
// reads the callee's address frame through the literal's sweep.

$ `stdlib/core/string.nu`

@ rb i n → i {
    ? <= n 0 { ^ 0 } {}
    : ~ i x 0
    ? > n 0 {
        : s a `ab`
        = x ( nurl_str_len a )
    } {}
    ^ + x ( rb - n 1 )
}

@ main → i { ^ ( rb 3 ) }

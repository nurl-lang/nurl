// AGORA-1296: a function that binds a literal, runs a loop, then reads the
// literal's length. The loop's relation states its blocks (F.BlkFrom), so
// the literal's sweep after the loop frees none of the caller's store.

$ `stdlib/core/string.nu`

@ lp i n → i {
    : s a `hello`
    : ~ i k 0
    : ~ i acc 0
    ~ < k 3 {
        = acc + acc k
        = k + k 1
    }
    ^ + + n acc ( nurl_str_len a )
}

@ main → i { ^ ( lp 1 ) }

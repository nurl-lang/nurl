// AGORA-1296: a function that binds a literal inside a loop's body. The
// loop's relation states the store's block premises (F.BlkNone and
// F.BlkBelow, as hsb and hids), which every round keeps: the round's
// literal block owns addresses below the next round's.

$ `stdlib/core/string.nu`

@ li i n → i {
    : ~ i k 0
    : ~ i acc 0
    ~ < k 3 {
        : s a `hi`
        = acc + acc ( nurl_str_len a )
        = k + k 1
    }
    ^ + n acc
}

@ main → i { ^ ( li 1 ) }

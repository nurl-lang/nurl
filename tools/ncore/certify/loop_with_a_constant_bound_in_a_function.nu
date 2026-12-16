// AGORA-1296: a numeric function whose loop has a constant bound. The
// rounds read their slots through A2.upd_same and upd_ne (upd unfolded
// nests an if per slot a round), and the wrapper from main keeps the
// function's term opaque, so whnf does not run the loop itself.

@ lp i n → i {
    : ~ i k 0
    : ~ i acc 0
    ~ < k 3 {
        = acc + acc k
        = k + k 1
    }
    ^ + n acc
}

@ main → i { ^ ( lp 1 ) }

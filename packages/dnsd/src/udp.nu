// packages/dnsd/src/udp.nu — a batch of requests over UDP.

$ `stdlib/core/vec.nu`
$ `stdlib/std/hostio.nu`
$ `stdlib/net/dnswire.nu`
$ `nums.nu`
$ `zone.nu`
$ `query.nu`
$ `answer.nu`
$ `peer.nu`

: i BATCH 64  // requests taken at once
: i UDP_SLOT 2048  // bytes one may have; the rest of a longer one is not read

// Answer request `k` of the batch. How many bytes the response has: 0 for
// none, and none goes to port 0, where nobody listens.
@ _answer_one Zone z ( Vec u ) buf ( Vec i ) lens ( Vec u ) peers i k ( Vec i ) a ( Vec i ) w ( Vec i ) comp ( Vec u ) out → i {
    : i peer * k 24
    ? <= ( peer_port peers peer ) 0 { ^ 0 } {}
    ^ ( respond z buf * k UDP_SLOT ( num lens k ) F a w comp out )
}

// Take the requests a socket has, answer them, send the responses. How many
// requests there were.
@ udp_batch Zone z i sock ( Vec u ) buf ( Vec i ) lens ( Vec u ) peers ( Vec i ) sizes ( Vec i ) a ( Vec i ) w ( Vec i ) comp ( Vec u ) out → i {
    : i n ( host_udp_recv sock buf UDP_SLOT lens peers )
    ? <= n 0 { ^ 0 } {}
    ( vec_clear [u] out )
    : ~ i k 0
    ~ < k n {
        ( put sizes k ( _answer_one z buf lens peers k a w comp out ) )
        = k + k 1
    }
    : i _sent ( host_udp_reply sock out sizes )
    ^ n
}

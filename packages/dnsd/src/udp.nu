// packages/dnsd/src/udp.nu — a batch of requests over UDP.

$ `stdlib/core/vec.nu`
$ `stdlib/std/hostio.nu`
$ `stdlib/net/dnswire.nu`
$ `nums.nu`
$ `zone.nu`
$ `query.nu`
$ `answer.nu`
$ `peer.nu`
$ `rate.nu`

: i BATCH 64  // requests taken at once
: i UDP_SLOT 2048  // bytes one may have; the rest of a longer one is not read

// What limits the responses: slots of a Vec.
: i LIM_SEED 0
: i LIM_NOW 1  // the time of this batch, in nanoseconds
: i LIM_INTERVAL 2  // nanoseconds from one response to the next; 0: no limit
: i LIM_WINDOW 3  // that many of them, as many responses as can go at once

// The response `respond` just wrote to `out`, made a truncated one: the
// question, TC, no records. It is no longer than its request.
@ cut_response ( Vec i ) a ( Vec u ) out → v {
    ( _truncated a out )
    ( _finish a out )
}

// The response just written at the end of `out` from `base` on: as it is,
// truncated, or taken back. Its length.
@ _limited ( Vec i ) lim ( Vec i ) rates i net ( Vec i ) a i base ( Vec u ) out → i {
    ? == ( num lim LIM_INTERVAL ) 0 { ^ - ( vec_len [u] out ) base } {}
    : i what ( rate_check rates ( num lim LIM_SEED ) net ( num a A_KIND ) ( num lim LIM_NOW ) ( num lim LIM_INTERVAL ) ( num lim LIM_WINDOW ) )
    ? == what RATE_CUT { ( cut_response a out ) } {}
    ? == what RATE_DROP { : b _t ( vec_truncate [u] out base ) } {}
    ^ - ( vec_len [u] out ) base
}

// Answer request `k` of the batch. How many bytes the response has: 0 for
// none, and none goes to port 0, where nobody listens.
@ _answer_one Zone z ( Vec u ) buf ( Vec i ) lens ( Vec u ) peers i k ( Vec i ) lim ( Vec i ) rates ( Vec i ) a ( Vec i ) w ( Vec i ) comp ( Vec u ) out → i {
    : i peer * k 24
    ? <= ( peer_port peers peer ) 0 { ^ 0 } {}
    : i base ( vec_len [u] out )
    : i n ( respond z buf * k UDP_SLOT ( num lens k ) F a w comp out )
    ? == n 0 { ^ 0 } {}
    ^ ( _limited lim rates ( network peers peer ) a base out )
}

// Take the requests a socket has, answer them, send the responses. How many
// requests there were.
@ udp_batch Zone z i sock ( Vec u ) buf ( Vec i ) lens ( Vec u ) peers ( Vec i ) sizes ( Vec i ) lim ( Vec i ) rates ( Vec i ) a ( Vec i ) w ( Vec i ) comp ( Vec u ) out → i {
    : i n ( host_udp_recv sock buf UDP_SLOT lens peers )
    ? <= n 0 { ^ 0 } {}
    ( vec_clear [u] out )
    : ~ i k 0
    ~ < k n {
        ( put sizes k ( _answer_one z buf lens peers k lim rates a w comp out ) )
        = k + k 1
    }
    : i _sent ( host_udp_reply sock out sizes )
    ^ n
}

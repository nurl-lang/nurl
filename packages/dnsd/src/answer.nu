// packages/dnsd/src/answer.nu — the response to a request.
//
// `respond` is the server, but for its sockets: the bytes of a request and
// the way it came in, the bytes of the response out. It allocates nothing
// (its Vecs are the caller's, used again for every request) and asks
// nothing of the system. It holds no zone: a question it understands is
// REFUSED, one it does not is FORMERR, NOTIMP or BADVERS.

$ `stdlib/core/vec.nu`
$ `stdlib/net/dnswire.nu`
$ `nums.nu`
$ `query.nu`

@ _here ( Vec i ) a ( Vec u ) out → i { ^ - ( vec_len [u] out ) ( num a A_BASE ) }

// ── the message ─────────────────────────────────────────────────

@ _put_opt ( Vec i ) a ( Vec u ) out → v {
    ( vec_push [u] out 0 )
    ( dns_put_u16 out DNS_TYPE_OPT )
    ( dns_put_u16 out UDP_SIZE )
    ( dns_put_u16 out << & >> ( num a A_RCODE ) 4 255 8 )
    ( dns_put_u16 out << ( num a A_DO ) 15 )
    ( dns_put_u16 out 0 )
}

@ _flags ( Vec i ) a → i {
    : i kept & ( num a A_FLAGS ) | 0x7800 | DNS_RD DNS_CD
    ^ | | DNS_QR kept & ( num a A_RCODE ) 15
}

@ _finish ( Vec i ) a ( Vec u ) out → v {
    : i base ( num a A_BASE )
    ( dns_set_u16 out + base 2 ( _flags a ) )
    ( dns_set_u16 out + base 4 ? > ( num a A_NAMELEN ) 0 1 0 )
    ( dns_set_u16 out + base 10 ( num a A_EDNS ) )
    ? != ( num a A_EDNS ) 0 { ( _put_opt a out ) } {}
}

@ _put_question ( Vec u ) q ( Vec i ) a ( Vec u ) out → v {
    : i at ( num a A_NAME )
    : i n ? > ( num a A_NAMELEN ) 0 + ( num a A_NAMELEN ) 4 0
    : ~ i k 0
    ~ < k n { ( vec_push [u] out # u ( dns_byte q + at k ) ) = k + k 1 }
}

// The response to the `len` bytes at `at` of `q`, at the end of `out`: how
// many bytes it has, 0 for none. `a` is an answer_state.
@ respond ( Vec u ) q i at i len ( Vec i ) a ( Vec u ) out → i {
    : i rcode ( read_request q at len a )
    ? == rcode DROP { ^ 0 } {}
    ( put a A_BASE ( vec_len [u] out ) )
    ( put a A_RCODE ? == rcode DNS_NOERROR DNS_REFUSED rcode )
    ( dns_put_header out ( num a A_ID ) 0 0 0 0 0 )
    ( _put_question q a out )
    ( _finish a out )
    ^ ( _here a out )
}

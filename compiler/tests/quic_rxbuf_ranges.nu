// std/quic_rxbuf.nu: chunks of a stream in any order, overlapping and
// repeated, against a plain model (one flag for each byte). And a peer that
// sends every second byte: the pieces kept are bounded, and adding them does
// not walk them all each time (AGORA-1421).
$ `stdlib/core/vec.nu`
$ `stdlib/std/quic_rxbuf.nu`

@ byte_at i at → u { ^ # u & + * at 7 / at 256 255 }

@ chunk i off i n → ( Vec u ) {
    : ( Vec u ) d ( vec_new [u] )
    : ~ i k 0
    ~ < k n { ( vec_push [u] d ( byte_at + off k ) ) = k + k 1 }
    ^ d
}

@ next i seed → i { ^ % + * seed 1103515245 12345 2147483648 }

// One stream of `len` bytes in random chunks; what is wrong, counted.
@ model i seed0 i len → i {
    : ~ i seed seed0
    : QuicRxBuf r ( quic_rxbuf_new len )
    : ( Vec b ) have ( vec_new [b] )
    : ~ i k 0
    ~ < k len { ( vec_push [b] have F ) = k + k 1 }
    : ~ i read 0
    : ~ i bad 0
    : ~ i turn 0
    ~ & < read len < turn 100000 {
        = turn + turn 1
        = seed ( next seed )
        : i off % / seed 64 len
        = seed ( next seed )
        : i most + 1 % / seed 64 40
        : i n ? > + off most len - len off most
        ? ! ( quic_rxbuf_add r off ( chunk off n ) ) { = bad + bad 1 } {}
        = k 0
        ~ < k n { ( vec_set [b] have + off k T ) = k + k 1 }
        : ~ i run read
        ~ & < run len ( vec_at [b] have run ) { = run + run 1 }
        ? != ( quic_rxbuf_avail r ) - run read { = bad + bad 1 } {}
        = seed ( next seed )
        ? == % / seed 64 4 0 {
            : ( Vec u ) got ( quic_rxbuf_read r + 1 % seed 50 )
            ~ x got {
                ? != x ( byte_at read ) { = bad + bad 1 } {}
                = read + read 1
            }
        } {}
    }
    ^ ? == read len bad + bad 1000000
}

@ main → i {
    : ~ i s 1
    : ~ i bad 0
    ~ <= s 40 { = bad + bad ( model * s 7919 + 200 * s 37 ) = s + s 1 }
    ( nurl_print `random streams, wrong: ` )
    ( nurl_println_int bad )

    // Every second byte, from the front and from the back.
    : i cap 262144
    : QuicRxBuf up ( quic_rxbuf_new cap )
    : ~ i taken 0
    ~ ( quic_rxbuf_add up * taken 2 ( chunk 0 1 ) ) { = taken + taken 1 }
    ( nurl_print `pieces kept: ` )
    ( nurl_println_int taken )
    // At the limit a piece more is refused, and a chunk that makes no more of
    // them is not: one there already, one that joins two, one over them all.
    : i last * 2 - taken 1
    ( nurl_print `one there: ` ) ( nurl_println ? ( quic_rxbuf_add up last ( chunk 0 1 ) ) `T` `F` )
    ( nurl_print `one apart: ` ) ( nurl_println ? ( quic_rxbuf_add up + last 10 ( chunk 0 1 ) ) `T` `F` )
    ( nurl_print `one between: ` ) ( nurl_println ? ( quic_rxbuf_add up 1 ( chunk 0 1 ) ) `T` `F` )
    ( nurl_print `one over all: ` ) ( nurl_println ? ( quic_rxbuf_add up 0 ( chunk 0 + last 1 ) ) `T` `F` )
    ( nurl_println ? == ( quic_rxbuf_avail up ) + last 1 `all of it` `not all` )
    : QuicRxBuf down ( quic_rxbuf_new cap )
    : ~ i k 0
    ~ < k 1000 { : b ok ( quic_rxbuf_add down - 4000 * k 2 ( chunk 0 1 ) ) = k + k 1 }
    // One chunk over all of them makes one piece.
    ( nurl_println ? ( quic_rxbuf_add down 0 ( chunk 0 4001 ) ) `joined` `refused` )
    ( nurl_println_int ( quic_rxbuf_avail down ) )
    ^ 0
}

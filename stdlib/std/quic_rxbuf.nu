// stdlib/std/quic_rxbuf.nu — ordered reassembly of an offset-addressed
// byte stream (CRYPTO frames per encryption level, STREAM frames per
// stream): chunks arrive at any offset, in any order, possibly
// overlapping or repeated; the reader takes the contiguous prefix.
//
//   ( quic_rxbuf_new cap )              → QuicRxBuf    refuse data past `cap` bytes of stream offset
//   ( quic_rxbuf_free r )               → v            early release (optional: the last owner
//                                                      of a QuicRxBuf releases it)
//   ( quic_rxbuf_add r off data )       → b            F when off+len exceeds the cap, or
//                                                      the data has QUIC_RX_MAX_RANGES gaps
//   ( quic_rxbuf_avail r )              → i            bytes contiguous from the read position
//   ( quic_rxbuf_read r n )             → ( Vec u )    OWNED, up to n bytes from the read position
//   ( quic_rxbuf_peek_u8 r k )          → i            byte k past the read position (0 if absent)
//   ( quic_rxbuf_consumed r )           → i            the read position (stream offset)
//   ( quic_rxbuf_highest r )            → i            one past the highest offset received
//   ( quic_rxbuf_set_cap r cap )        → v            raise the cap (flow-control window grows)
//
// Storage is one byte buffer grown to the highest offset seen plus a
// sorted, merged list of [start,end) ranges. The read position is kept
// with the buffer: bytes before it are dead and reclaimed when the
// buffer is compacted (once the dead prefix is 16 KB and a quarter of
// what waits), so a long-lived stream does not grow without bound.

$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/core/rcbox.nu`

// How many separate pieces of a stream are kept. Loss and reordering leave a
// few; the connection of a peer that leaves this many is closed.
: i QUIC_RX_MAX_RANGES 1024

// Sealed (`raw`): `base` and `consumed` place the stream in `buf`, and
// the copy into it trusts them.
raw : QuicRxBufImpl {
    ( Vec u ) buf
    i base
    ( Vec i ) ranges
    i consumed
    i cap
    i highest
}

// A QuicRxBuf is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same state, and the last owner releases it.
: QuicRxBuf { ( Shared QuicRxBufImpl ) ctl }

@ QuicRxBuf_share QuicRxBuf h → QuicRxBuf { ^ @ QuicRxBuf { ( shared_clone [QuicRxBufImpl] . h ctl ) } }

@ QuicRxBuf_drop sink QuicRxBuf h → v {}

@ __QuicRxBuf_ptr QuicRxBuf h → *QuicRxBufImpl { ^ ( shared_ptr [QuicRxBufImpl] . h ctl ) }

@ quic_rxbuf_new i cap → QuicRxBuf {
    : ( Shared QuicRxBufImpl ) r__box ( shared_zero [QuicRxBufImpl] )
    : *QuicRxBufImpl r ( shared_ptr [QuicRxBufImpl] r__box )
    = . r buf ( vec_new [u] )
    = . r base 0
    = . r ranges ( vec_new [i] )
    = . r consumed 0
    = . r cap cap
    = . r highest 0
    ^ @ QuicRxBuf { r__box }
}

// Let go of `r` now rather than at the end of its owner's scope.
@ quic_rxbuf_free sink QuicRxBuf r → v {}

@ quic_rxbuf_consumed QuicRxBuf r__h → i {
    : *QuicRxBufImpl r ( __QuicRxBuf_ptr r__h )
    ^ . r consumed
}

@ quic_rxbuf_highest QuicRxBuf r__h → i {
    : *QuicRxBufImpl r ( __QuicRxBuf_ptr r__h )
    ^ . r highest
}

@ quic_rxbuf_set_cap QuicRxBuf r__h i cap → v {
    : *QuicRxBufImpl r ( __QuicRxBuf_ptr r__h )
    = . r cap cap
}

@ __qrb_ri ( Vec i ) v i k → i {
    ?? ( vec_get [i] v k ) { T x → ^ x F → ^ 0 }
}

@ __qrb_bget ( Vec u ) v i k → i {
    ?? ( vec_get [u] v k ) { T x → ^ # i x F _ → ^ 0 }
}

@ quic_rxbuf_add QuicRxBuf r__h i off ( Vec u ) data → b {
    : ~ * QuicRxBufImpl r ( __QuicRxBuf_ptr r__h )
    ^ ( _quic_rxbuf_add_in . r 0 off data )
}

@ _quic_rxbuf_add_in inout QuicRxBufImpl r i off ( Vec u ) data → b {
    : i n ( vec_len [u] data )
    // off in [0, cap], then n against what is left: off + n is formed only
    // once it cannot wrap past the cap test.
    ? | | < off 0 > off . r cap > n - . r cap off { ^ F } {}
    : i end + off n
    ? > end . r highest { = . r highest end } {}
    ? == n 0 { ^ T } {}
    // Bytes already consumed are a retransmission of what was read.
    ? <= end . r consumed { ^ T } {}
    : ~ i s off
    : ~ i copy_from 0
    ? < s . r consumed { = copy_from - . r consumed s = s . r consumed } {}
    // A peer that fills its window with single bytes a byte apart would have
    // us keep, search and move a range for each of them. (A chunk that joins
    // pieces, or lies in one, makes no more of them.)
    : i pieces / ( vec_len [i] . r ranges ) 2
    ? & >= pieces QUIC_RX_MAX_RANGES >= ( __qrb_ends_from . r ranges pieces s ) ( __qrb_starts_past . r ranges pieces end ) { ^ F } {}
    : i rel - s . r base
    : i rel_end - end . r base
    ? > rel_end ( vec_len [u] . r buf ) { : b _g ( vec_resize_zeroed [u] . r buf rel_end ) } {}
    : *u dst ( vec_data [u] . r buf )
    : *u src ( vec_data [u] data )
    ( nurl_memcpy # s + # i dst rel # s + # i src copy_from - end s )
    ( __qrb_merge . r ranges s end )
    ^ T
}

// The first range that ends at `x` or later: `n` ranges, two words each.
@ __qrb_ends_from ( Vec i ) ranges i n i x → i {
    : ~ i lo 0
    : ~ i hi n
    ~ < lo hi {
        : i mid / + lo hi 2
        ? < ( vec_at [i] ranges + * mid 2 1 ) x { = lo + mid 1 } { = hi mid }
    }
    ^ lo
}

// The first range that starts past `x`.
@ __qrb_starts_past ( Vec i ) ranges i n i x → i {
    : ~ i lo 0
    : ~ i hi n
    ~ < lo hi {
        : i mid / + lo hi 2
        ? > ( vec_at [i] ranges * mid 2 ) x { = hi mid } { = lo + mid 1 }
    }
    ^ lo
}

// Put [s, e) into the sorted, merged ranges, in place: the ranges it
// overlaps or touches become one.
@ __qrb_merge ( Vec i ) ranges i s i e → v {
    : i n / ( vec_len [i] ranges ) 2
    : i from ( __qrb_ends_from ranges n s )
    : i to ( __qrb_starts_past ranges n e )
    ? >= from to {
        ( vec_insert [i] ranges * from 2 e )
        ( vec_insert [i] ranges * from 2 s )
        ^
    } {}
    : i first ( vec_at [i] ranges * from 2 )
    : i last ( vec_at [i] ranges - * to 2 1 )
    ( vec_set [i] ranges * from 2 ? < s first s first )
    ( vec_set [i] ranges + * from 2 1 ? > e last e last )
    // Close the gap the absorbed ranges leave.
    : i gone * - - to from 1 2
    ? == gone 0 { ^ } {}
    : ~ i k * to 2
    ~ < k * n 2 {
        ( vec_set [i] ranges - k gone ( vec_at [i] ranges k ) )
        = k + k 1
    }
    ( vec_truncate [i] ranges - * n 2 gone )
}

@ __qrb_avail inout QuicRxBufImpl r → i {
    ? == ( vec_len [i] . r ranges ) 0 { ^ 0 } {}
    : i rs ( __qrb_ri . r ranges 0 )
    : i re ( __qrb_ri . r ranges 1 )
    ? > rs . r consumed { ^ 0 } {}
    ? <= re . r consumed { ^ 0 } {}
    ^ - re . r consumed
}

@ quic_rxbuf_avail QuicRxBuf r__h → i {
    : ~ * QuicRxBufImpl r ( __QuicRxBuf_ptr r__h )
    ^ ( __qrb_avail . r 0 )
}

@ quic_rxbuf_peek_u8 QuicRxBuf r__h i k → i {
    : ~ * QuicRxBufImpl r ( __QuicRxBuf_ptr r__h )
    ? >= k ( __qrb_avail . r 0 ) { ^ 0 } {}
    ^ ( __qrb_bget . r buf - + . r consumed k . r base )
}

// Drop the dead prefix once it is worth a copy: what stays is moved, so it goes
// when it is a quarter of that. A byte is moved four times at most then, however
// full the window is.
@ __qrb_compact inout QuicRxBufImpl r → v {
    : i dead - . r consumed . r base
    : i live - ( vec_len [u] . r buf ) dead
    ? || < dead 16384 < * 4 dead live { ^ } {}
    ? <= live 0 { = . r buf ( vec_new [u] ) } { ( bytes_drop_front . r buf dead ) }
    = . r base . r consumed
    // the first range starts at or before consumed by construction;
    // ranges are absolute offsets, nothing to shift.
    ? > ( vec_len [i] . r ranges ) 0 {
        ? < ( __qrb_ri . r ranges 0 ) . r consumed {
            : b _ok ( vec_set [i] . r ranges 0 . r consumed )
        } {}
    } {}
}

@ quic_rxbuf_read QuicRxBuf r__h i n → ( Vec u ) {
    : ~ * QuicRxBufImpl r ( __QuicRxBuf_ptr r__h )
    : i avail ( __qrb_avail . r 0 )
    : i take ? < n avail n avail
    ? <= take 0 { ^ ( vec_new [u] ) } {}
    : i rel - . r consumed . r base
    : ( Vec u ) out ( bytes_slice . r buf rel + rel take )
    = . r consumed + . r consumed take
    ( __qrb_compact . r 0 )
    ^ out
}

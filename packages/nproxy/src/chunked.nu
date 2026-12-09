// packages/nproxy/src/chunked.nu — where a chunked body ends, found while
// it streams past.
//
// A proxy forwards a chunked body as the bytes it received (RFC 9112 §7.1)
// and needs only to know where it ends: that is where the next message on
// the connection begins. `ck_scan` walks the framing of whatever bytes
// arrived, resuming from the state the last call left, and skips a chunk's
// data in one step however large it is — the bytes themselves are never
// looked at or copied.
//
// The framing is checked as strictly as the head parser checks heads:
// hex digits only (at most 15, so a size never overflows), CRLF after the
// size line and after every chunk's data, a bounded chunk extension and a
// bounded trailer section. Anything else makes the scan fail, and the
// connection carrying it is closed rather than resynchronised.
//
//   ( ck_new )                                   → ChunkScan
//   ( ck_scan inout ChunkScan c ( Slice u ) b i from ) → i
//       offset in `b` just past the body's end, -1 when the body goes on
//       past `b`, -2 on a framing error

$ `stdlib/core/slice.nu`

: ChunkScan {
    i st  // state, below
    i rem  // data bytes left in the current chunk
    i digits  // hex digits read on this size line
    i run  // bytes of the current extension or trailer line
    i trailer  // trailer bytes in all
}

// States.
@ __ck_size → i { ^ 0 }  // reading the size's hex digits
@ __ck_ext → i { ^ 1 }  // a chunk extension, up to CR
@ __ck_size_lf → i { ^ 2 }  // CR seen after the size line
@ __ck_data → i { ^ 3 }  // chunk data
@ __ck_data_cr → i { ^ 4 }  // the CR after data
@ __ck_data_lf → i { ^ 5 }  // the LF after data
@ __ck_tr_start → i { ^ 6 }  // the start of a trailer line (or the end)
@ __ck_tr_line → i { ^ 7 }  // inside a trailer line
@ __ck_tr_lf → i { ^ 8 }  // CR seen after a trailer line
@ __ck_end_lf → i { ^ 9 }  // CR of the final empty line seen

@ ck_max_ext → i { ^ 4096 }

@ ck_max_trailer → i { ^ 8192 }

@ ck_new → ChunkScan { ^ @ ChunkScan { 0 0 0 0 0 } }

@ __ck_hex i c → i {
    ? & >= c 48 <= c 57 { ^ - c 48 } {}
    : i l | c 32
    ? & >= l 97 <= l 102 { ^ - l 87 } {}
    ^ -1
}

@ ck_scan inout ChunkScan c ( Slice u ) b i from → i {
    : i n ( slice_len [u] b )
    : ~ i k from
    ~ < k n {
        : i st . c st
        ? == st 3 {
            // data: skip what is here of it at once
            : i avail - n k
            ? < avail . c rem {
                = . c rem - . c rem avail
                ^ -1
            } {}
            = k + k . c rem
            = . c rem 0
            = . c st 4
        } {
            : i ch ( slice_byte b k )
            = k + k 1
            ? == st 0 {
                : i h ( __ck_hex ch )
                ? >= h 0 {
                    ? >= . c digits 15 { ^ -2 } {}
                    = . c rem + * . c rem 16 h
                    = . c digits + . c digits 1
                    continue
                } {}
                ? == . c digits 0 { ^ -2 } {}
                ? == ch 13 { = . c st 2 continue } {}
                ? | == ch 59 | == ch 32 == ch 9 { = . c st 1 = . c run 0 continue } {}
                ^ -2
            } {}
            ? == st 1 {
                ? == ch 13 { = . c st 2 continue } {}
                ? == ch 10 { ^ -2 } {}
                = . c run + . c run 1
                ? > . c run ( ck_max_ext ) { ^ -2 } {}
                continue
            } {}
            ? == st 2 {
                ? != ch 10 { ^ -2 } {}
                = . c digits 0
                ? == . c rem 0 { = . c st 6 = . c run 0 } { = . c st 3 }
                continue
            } {}
            ? == st 4 {
                ? != ch 13 { ^ -2 } {}
                = . c st 5
                continue
            } {}
            ? == st 5 {
                ? != ch 10 { ^ -2 } {}
                = . c st 0
                continue
            } {}
            ? == st 6 {
                ? == ch 13 { = . c st 9 continue } {}
                ? == ch 10 { ^ -2 } {}
                = . c st 7
                = . c trailer + . c trailer 1
                continue
            } {}
            ? == st 7 {
                ? == ch 13 { = . c st 8 continue } {}
                ? == ch 10 { ^ -2 } {}
                = . c trailer + . c trailer 1
                ? > . c trailer ( ck_max_trailer ) { ^ -2 } {}
                continue
            } {}
            ? == st 8 {
                ? != ch 10 { ^ -2 } {}
                = . c st 6
                continue
            } {}
            // st 9: the LF that ends the body
            ? != ch 10 { ^ -2 } {}
            = . c st 0
            = . c rem 0
            = . c trailer 0
            ^ k
        }
    }
    ^ -1
}

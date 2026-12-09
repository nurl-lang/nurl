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
// size line and after every chunk's data, chunk extensions as RFC 9112
// 7.1.1 writes them (`;` name, maybe `=` and a token or quoted string), a
// trailer section of `name: value` lines, and both bounded — the trailer
// section counted whole, line ends included. Anything else makes the
// scan fail, and the connection carrying it is closed rather than
// resynchronised.
//
//   ( ck_new )                                   → ChunkScan
//   ( ck_scan inout ChunkScan c ( Slice u ) b i from ) → i
//       offset in `b` just past the body's end, -1 when the body goes on
//       past `b`, -2 on a framing error
//   ( ck_scan_into … ( Vec u ) out )              → i
//       the same, with the chunks' data appended to `out`: the body
//       decoded, for a client that cannot read the framing
//   . c data                                      the data bytes the
//       size lines so far announced (what a body limit is checked by)

$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`

: ChunkScan {
    i st  // state, below
    i rem  // data bytes left in the current chunk
    i digits  // hex digits read on this size line
    i run  // bytes of the current extension
    i trailer  // trailer-section bytes in all
    i data  // data bytes announced so far
}

// States.
@ __ck_size → i { ^ 0 }  // reading the size's hex digits
@ __ck_size_lf → i { ^ 2 }  // CR seen after the size line
@ __ck_data → i { ^ 3 }  // chunk data
@ __ck_data_cr → i { ^ 4 }  // the CR after data
@ __ck_data_lf → i { ^ 5 }  // the LF after data
@ __ck_tr_start → i { ^ 6 }  // the start of a trailer line (or the end)
@ __ck_tr_name → i { ^ 7 }  // a trailer field's name, up to `:`
@ __ck_tr_lf → i { ^ 8 }  // CR seen after a trailer line
@ __ck_end_lf → i { ^ 9 }  // CR of the final empty line seen
@ __ck_ext_ws → i { ^ 10 }  // whitespace after the size, before `;`
@ __ck_tr_value → i { ^ 11 }  // a trailer field's value, up to CR
// A chunk extension (RFC 9112 7.1.1):
//   *( BWS ";" BWS name [ BWS "=" BWS ( token / quoted-string ) ] )
@ __ck_ext_semi → i { ^ 12 }  // after `;`: BWS, then a name
@ __ck_ext_after → i { ^ 13 }  // BWS after an extension: `;` next
@ __ck_ext_closed → i { ^ 20 }  // right after a quoted value: BWS, `;` or CR
@ __ck_ext_name → i { ^ 14 }  // in a name
@ __ck_ext_name_ws → i { ^ 15 }  // BWS after a name: `=`, `;` or CR
@ __ck_ext_eq → i { ^ 16 }  // after `=`: BWS, then a value
@ __ck_ext_tok → i { ^ 17 }  // in a token value
@ __ck_ext_q → i { ^ 18 }  // in a quoted-string value
@ __ck_ext_qp → i { ^ 19 }  // the byte after a `\` in one

@ ck_max_ext → i { ^ 4096 }

@ ck_max_trailer → i { ^ 8192 }

@ ck_new → ChunkScan { ^ @ ChunkScan { 0 0 0 0 0 0 } }

@ __ck_hex i c → i {
    ? & >= c 48 <= c 57 { ^ - c 48 } {}
    : i l | c 32
    ? & >= l 97 <= l 102 { ^ - l 87 } {}
    ^ -1
}

// A token byte (RFC 9110 5.6.2): a field name's, an extension name's.
@ __ck_tchar i c → b {
    ? | & >= c 97 <= c 122 | & >= c 65 <= c 90 & >= c 48 <= c 57 { ^ T } {}
    ? | | | | | | == c 33 == c 35 == c 36 == c 37 == c 38 == c 39 == c 42 { ^ T } {}
    ^ | | | | | | == c 43 == c 45 == c 46 == c 94 == c 95 == c 96 | == c 124 == c 126
}

// A control byte no extension or field value may hold (HTAB may).
@ __ck_ctl i c → b { ^ | & < c 32 != c 9 == c 127 }

// The next extension state after byte `ch` in state `st`; 2 when the
// size line's CR is reached, -1 when the byte breaks the grammar.
@ __ck_ext_step i st i ch → i {
    : b ws | == ch 32 == ch 9
    : b tc ( __ck_tchar ch )
    ? == st 10 { ^ ? ws 10 ? == ch 59 12 -1 } {}
    ? == st 12 { ^ ? ws 12 ? tc 14 -1 } {}
    ? == st 14 { ^ ? tc 14 ? ws 15 ? == ch 61 16 ? == ch 59 12 ? == ch 13 2 -1 } {}
    ? == st 15 { ^ ? ws 15 ? == ch 61 16 ? == ch 59 12 -1 } {}
    ? == st 16 { ^ ? ws 16 ? == ch 34 18 ? tc 17 -1 } {}
    ? == st 17 { ^ ? tc 17 ? ws 13 ? == ch 59 12 ? == ch 13 2 -1 } {}
    ? == st 18 { ^ ? == ch 34 20 ? == ch 92 19 ? ( __ck_ctl ch ) -1 18 } {}
    ? == st 19 { ^ ? ( __ck_ctl ch ) -1 18 } {}
    ? == st 20 { ^ ? ws 13 ? == ch 59 12 ? == ch 13 2 -1 } {}
    // 13: whitespace after an extension, which only a `;` may follow
    ^ ? ws 13 ? == ch 59 12 -1
}

@ ck_scan inout ChunkScan c ( Slice u ) b i from → i {
    : ( Vec u ) none ( vec_new [u] )
    ^ ( ck_scan_into c b from F none )
}

@ ck_scan_into inout ChunkScan c ( Slice u ) b i from b keep ( Vec u ) out → i {
    : i n ( slice_len [u] b )
    : ~ i k from
    ~ < k n {
        : i st . c st
        ? == st 3 {
            // data: skip what is here of it at once (or keep it)
            : i avail - n k
            ? < avail . c rem {
                ? keep { ( bytes_extend_slice out ( slice_window [u] b k avail ) ) } {}
                = . c rem - . c rem avail
                ^ -1
            } {}
            ? keep { ( bytes_extend_slice out ( slice_window [u] b k . c rem ) ) } {}
            = k + k . c rem
            = . c rem 0
            = . c st 4
        } {
            : i ch ( slice_byte b k )
            = k + k 1
            // the trailer section is bounded as a whole, line ends too
            ? | & >= st 6 <= st 9 == st 11 {
                = . c trailer + . c trailer 1
                ? > . c trailer ( ck_max_trailer ) { ^ -2 } {}
            } {}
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
                = . c run 0
                ? == ch 59 { = . c st 12 continue } {}
                ? | == ch 32 == ch 9 { = . c st 10 continue } {}
                ^ -2
            } {}
            ? | == st 10 >= st 12 {
                // (whitespace only between the parts: never before CR)
                = . c run + . c run 1
                ? > . c run ( ck_max_ext ) { ^ -2 } {}
                = . c st ( __ck_ext_step st ch )
                ? < . c st 0 { ^ -2 } {}
                continue
            } {}
            ? == st 2 {
                ? != ch 10 { ^ -2 } {}
                = . c digits 0
                ? == . c rem 0 { = . c st 6 } {
                    // the announced total, held below 2^62 (it is only
                    // ever compared with a limit)
                    : i cap 4611686018427387904
                    = . c data ? > . c rem - cap . c data cap + . c data . c rem
                    = . c st 3
                }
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
                ? ! ( __ck_tchar ch ) { ^ -2 } {}
                = . c st 7
                continue
            } {}
            ? == st 7 {
                ? == ch 58 { = . c st 11 continue } {}
                ? ! ( __ck_tchar ch ) { ^ -2 } {}
                continue
            } {}
            ? == st 11 {
                ? == ch 13 { = . c st 8 continue } {}
                ? ( __ck_ctl ch ) { ^ -2 } {}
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

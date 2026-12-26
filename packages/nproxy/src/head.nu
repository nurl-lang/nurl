// packages/nproxy/src/head.nu — HTTP/1.1 message heads parsed in place.
//
// A head is parsed straight out of the connection's read buffer: the
// request line, the status line and every header are recorded as
// offsets into that buffer, never copied. One parse costs no allocation —
// the header table is a connection-level `( Vec i )` that is cleared and
// refilled per message — so a keep-alive connection serves request after
// request on the memory it was given when it opened.
//
// The parser is strict where a lenient one lets two parties disagree on
// where a message ends (RFC 9112 §11.2, request smuggling): CRLF line
// ends only, no whitespace between a field name and its colon, no
// obs-fold, Content-Length digits only and one value however often it is
// repeated, Transfer-Encoding `chunked` only and never beside a
// Content-Length, one Host. Everything it refuses is answered 400 (or 501
// for a transfer coding it does not implement) and the connection closed.
//
//   ( hd_find_end ( Slice u ) b i from )              → i   end of head, or -1
//   ( hd_parse_request ( Slice u ) b i end ( Vec i ) hs ) → !ReqHead i
//   ( hd_parse_response ( Slice u ) b i end ( Vec i ) hs ) → !RespHead i
//       hs: per header HD_STRIDE ints — kind, name off, name len,
//       value off, value len. The Err arm is the status to answer.
//
// Header kinds (`hd_kind_*`) name the fields a proxy acts on; every other
// field is kind 0 and passes through untouched.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ hd_stride → i { ^ 5 }

@ hd_kind_other → i { ^ 0 }

@ hd_kind_host → i { ^ 1 }

@ hd_kind_content_length → i { ^ 2 }

@ hd_kind_transfer_encoding → i { ^ 3 }

@ hd_kind_connection → i { ^ 4 }

@ hd_kind_keep_alive → i { ^ 5 }

@ hd_kind_proxy_connection → i { ^ 6 }

@ hd_kind_te → i { ^ 7 }

@ hd_kind_trailer → i { ^ 8 }

@ hd_kind_upgrade → i { ^ 9 }

@ hd_kind_expect → i { ^ 10 }

@ hd_kind_x_forwarded_for → i { ^ 11 }

@ hd_kind_x_real_ip → i { ^ 12 }

@ hd_kind_x_forwarded_proto → i { ^ 13 }

@ hd_kind_x_forwarded_host → i { ^ 14 }

@ hd_kind_server → i { ^ 15 }

@ hd_kind_date → i { ^ 16 }

@ hd_kind_if_modified_since → i { ^ 17 }

@ hd_kind_range → i { ^ 18 }

@ hd_kind_if_none_match → i { ^ 19 }

@ hd_kind_if_match → i { ^ 20 }

@ hd_kind_if_unmodified_since → i { ^ 21 }

@ hd_kind_if_range → i { ^ 22 }

// Hop-by-hop fields (RFC 9110 §7.6.1): they describe one connection and
// are never forwarded. Upgrade is forwarded only on an upgrade.
@ hd_is_hop_by_hop i kind → b {
    ^ & >= kind 2 <= kind 9
}

@ hd_method_other → i { ^ 0 }

@ hd_method_get → i { ^ 1 }

@ hd_method_head → i { ^ 2 }

@ hd_method_post → i { ^ 3 }

@ hd_method_put → i { ^ 4 }

@ hd_method_delete → i { ^ 5 }

@ hd_method_options → i { ^ 6 }

@ hd_method_patch → i { ^ 7 }

@ hd_method_connect → i { ^ 8 }

@ hd_method_trace → i { ^ 9 }

// A request head: spans into the buffer it was parsed from.
: ReqHead {
    i len  // bytes of the head, final CRLF included
    i method
    i m_off
    i m_len
    i t_off  // request-target
    i t_len
    i p_off  // where its origin form (path and query) starts: t_off,
    //  or past an absolute-form target's scheme and authority
    i minor  // HTTP/1.minor
    i host_off  // the authority: an absolute-form target's, else the
    //  Host field's; -1: neither
    i host_len
    i clen  // -1: no Content-Length
    b chunked
    b close  // the client asked to close after this exchange
    b upgrade  // Connection: upgrade with an Upgrade field
    b expect100
    i nhdr
}

// A response head.
: RespHead {
    i len
    i status
    i minor
    i clen
    b chunked
    b close
    b upgrade
    i nhdr
    // a transfer coding other than chunked: refused by whoever knows the
    // response has a body (a HEAD's, a 304's may name one, RFC 9112 §6.1)
    b te_other
}

// What the field section said, for either kind of message.
: __HdFields {
    i host_off
    i host_len
    i clen
    b chunked
    b te_other  // a transfer coding other than chunked
    b conn_close
    b conn_keep
    b conn_upgrade
    b has_upgrade
    b expect100
    i nhdr
    i end  // offset after the empty line
}

// ── scanning ───────────────────────────────────────────────────────

// Offset just past the CRLFCRLF that ends a head, or -1. `from` resumes a
// scan that found nothing in the bytes before it, so a head arriving in
// many reads is scanned once in all.
@ hd_find_end ( Slice u ) b i from → i {
    : i n ( slice_len [u] b )
    : ~ i k ? < from 3 3 from
    ~ < k n {
        ? == ( slice_byte b k ) 10 {
            ? & == ( slice_byte b - k 1 ) 13 & == ( slice_byte b - k 2 ) 10 == ( slice_byte b - k 3 ) 13 {
                ^ + k 1
            } {}
        } {}
        = k + k 1
    }
    ^ -1
}

// RFC 9110 §5.6.2 tchar.
// Is byte `c` in the set the 128-bit map lo:hi holds (bit c of `lo`
// below 64, bit c-64 of `hi` above)? A shift and a mask: no table to
// load, no chain of compares, for the bytes every head is made of.
inline @ __hd_in i c i lo i hi → b {
    ? < c 64 { ^ != 0 & >> lo c 1 } {}
    ? < c 128 { ^ != 0 & >> hi - c 64 1 } {}
    ^ F
}

// tchar (RFC 9110 5.6.2): ALPHA DIGIT and !#$%&'*+-.^_`|~
inline @ hd_tchar i c → b { ^ ( __hd_in c 288068722172624896 6341068274398134270 ) }

// `b[off..off+len)` equals the lower-case ASCII `lit`, ignoring case. The
// fields compared hold letters, digits and `-` only, where `| c 32` folds
// case and leaves the rest alone.
@ hd_ci_eq ( Slice u ) b i off i len s lit → b {
    : ( Slice u ) l ( slice_of_str lit )
    ? != len ( slice_len [u] l ) { ^ F } {}
    : ~ i k 0
    ~ < k len {
        ? != | ( slice_byte b + off k ) 32 ( slice_byte l k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// The kind of a field name.
@ hd_name_kind ( Slice u ) b i off i len → i {
    : i c0 | ( slice_byte b off ) 32
    ? == len 4 {
        ? ( hd_ci_eq b off len `host` ) { ^ 1 } {}
        ? ( hd_ci_eq b off len `date` ) { ^ 16 } {}
        ^ 0
    } {}
    ? == len 14 { ? ( hd_ci_eq b off len `content-length` ) { ^ 2 } {} ^ 0 } {}
    ? == len 17 {
        ? == c0 116 { ? ( hd_ci_eq b off len `transfer-encoding` ) { ^ 3 } {} ^ 0 } {}
        ? == c0 105 { ? ( hd_ci_eq b off len `if-modified-since` ) { ^ 17 } {} ^ 0 } {}
        ? ( hd_ci_eq b off len `x-forwarded-proto` ) { ^ 13 } {}
        ^ 0
    } {}
    ? == len 10 {
        ? ( hd_ci_eq b off len `connection` ) { ^ 4 } {}
        ? ( hd_ci_eq b off len `keep-alive` ) { ^ 5 } {}
        ^ 0
    } {}
    ? == len 16 {
        ? ( hd_ci_eq b off len `proxy-connection` ) { ^ 6 } {}
        ? ( hd_ci_eq b off len `x-forwarded-host` ) { ^ 14 } {}
        ^ 0
    } {}
    ? == len 2 { ? ( hd_ci_eq b off len `te` ) { ^ 7 } {} ^ 0 } {}
    ? == len 7 {
        ? ( hd_ci_eq b off len `trailer` ) { ^ 8 } {}
        ? ( hd_ci_eq b off len `upgrade` ) { ^ 9 } {}
        ^ 0
    } {}
    ? == len 6 {
        ? ( hd_ci_eq b off len `expect` ) { ^ 10 } {}
        ? ( hd_ci_eq b off len `server` ) { ^ 15 } {}
        ^ 0
    } {}
    ? == len 15 { ? ( hd_ci_eq b off len `x-forwarded-for` ) { ^ 11 } {} ^ 0 } {}
    ? == len 9 { ? ( hd_ci_eq b off len `x-real-ip` ) { ^ 12 } {} ^ 0 } {}
    ? == len 5 { ? ( hd_ci_eq b off len `range` ) { ^ 18 } {} ^ 0 } {}
    ? == len 13 { ? ( hd_ci_eq b off len `if-none-match` ) { ^ 19 } {} ^ 0 } {}
    ? == len 8 {
        ? ( hd_ci_eq b off len `if-match` ) { ^ 20 } {}
        ? ( hd_ci_eq b off len `if-range` ) { ^ 22 } {}
        ^ 0
    } {}
    ? == len 19 { ? ( hd_ci_eq b off len `if-unmodified-since` ) { ^ 21 } {} ^ 0 } {}
    ^ 0
}

// Content-Length digits → value; -1 when not 1*DIGIT or past 2^60.
@ __hd_parse_len ( Slice u ) b i off i len → i {
    ? | == len 0 > len 18 { ^ -1 } {}
    : ~ i v 0
    : ~ i k 0
    ~ < k len {
        : i c ( slice_byte b + off k )
        ? | < c 48 > c 57 { ^ -1 } {}
        = v + * v 10 - c 48
        = k + k 1
    }
    ^ v
}

// One comma-separated token list (Connection), folded into the flags.
@ __hd_conn_tokens ( Slice u ) b i off i len __HdFields f → __HdFields {
    : ~ __HdFields r f
    : i e + off len
    : ~ i k off
    ~ < k e {
        // skip separators and OWS
        ~ & < k e | == ( slice_byte b k ) 44 | == ( slice_byte b k ) 32 == ( slice_byte b k ) 9 { = k + k 1 }
        : i s k
        ~ & < k e & != ( slice_byte b k ) 44 & != ( slice_byte b k ) 32 != ( slice_byte b k ) 9 { = k + k 1 }
        : i tl - k s
        ? > tl 0 {
            ? ( hd_ci_eq b s tl `close` ) { = . r conn_close T } {}
            ? ( hd_ci_eq b s tl `keep-alive` ) { = . r conn_keep T } {}
            ? ( hd_ci_eq b s tl `upgrade` ) { = . r conn_upgrade T } {}
        } {}
    }
    ^ r
}

// Does the comma-separated list (Expect) name `tok`? A member's
// parameters (`;…`) are not part of its name.
@ __hd_has_token ( Slice u ) b i off i len s tok → b {
    : i e + off len
    : ~ i k off
    ~ < k e {
        ~ & < k e | == ( slice_byte b k ) 44 | == ( slice_byte b k ) 32 == ( slice_byte b k ) 9 { = k + k 1 }
        : i s k
        ~ & < k e & != ( slice_byte b k ) 44 & != ( slice_byte b k ) 59 & != ( slice_byte b k ) 32 != ( slice_byte b k ) 9 { = k + k 1 }
        : i tl - k s
        ? & > tl 0 ( hd_ci_eq b s tl tok ) { ^ T } {}
        // the rest of this member, to its comma
        ~ & < k e != ( slice_byte b k ) 44 { = k + k 1 }
    }
    ^ F
}

// The field section from `p` to the empty line, one row per field into
// `hs`. Err: the status to answer.
@ __hd_fields ( Slice u ) b i p0 i end ( Vec i ) hs b is_request → !__HdFields i {
    : ~ __HdFields f @ __HdFields { -1 0 -1 F F F F F F F 0 end }
    : ~ i p p0
    ~ T {
        ? >= + p 1 end { ^ @ !__HdFields i { F 400 } } {}
        : i c ( slice_byte b p )
        ? == c 13 {
            // the empty line
            ? != ( slice_byte b + p 1 ) 10 { ^ @ !__HdFields i { F 400 } } {}
            = . f end + p 2
            ^ @ !__HdFields i { T f }
        } {}
        // field-name: 1*tchar, then ':' with nothing between (obs-fold
        // and `name :` both land here)
        : i ns p
        ~ ( hd_tchar ( slice_byte b p ) ) { = p + p 1 }
        : i nl - p ns
        ? | == nl 0 != ( slice_byte b p ) 58 { ^ @ !__HdFields i { F 400 } } {}
        = p + p 1
        ~ | == ( slice_byte b p ) 32 == ( slice_byte b p ) 9 { = p + p 1 }
        : i vs p
        // field-value: VCHAR / obs-text / SP / HTAB up to CR
        ~ T {
            : i v ( slice_byte b p )
            ? == v 13 { break } {}
            ? | & < v 32 != v 9 == v 127 { ^ @ !__HdFields i { F 400 } } {}
            = p + p 1
        }
        ? != ( slice_byte b + p 1 ) 10 { ^ @ !__HdFields i { F 400 } } {}
        : ~ i ve p
        ~ & > ve vs | == ( slice_byte b - ve 1 ) 32 == ( slice_byte b - ve 1 ) 9 { = ve - ve 1 }
        : i vl - ve vs
        = p + p 2
        : i kind ( hd_name_kind b ns nl )
        ? == kind 1 {
            ? >= . f host_off 0 { ^ @ !__HdFields i { F 400 } } {}
            = . f host_off vs
            = . f host_len vl
        } {}
        ? == kind 2 {
            : i v ( __hd_parse_len b vs vl )
            ? < v 0 { ^ @ !__HdFields i { F 400 } } {}
            ? & >= . f clen 0 != . f clen v { ^ @ !__HdFields i { F 400 } } {}
            = . f clen v
        } {}
        ? == kind 3 {
            ? ( hd_ci_eq b vs vl `chunked` ) {
                ? . f chunked { ^ @ !__HdFields i { F 400 } } {}
                = . f chunked T
            } { = . f te_other T }
        } {}
        ? == kind 4 { = f ( __hd_conn_tokens b vs vl f ) } {}
        ? == kind 9 { = . f has_upgrade T } {}
        // (a list: `Expect: 100-continue, 100-continue` asks it too)
        ? & is_request == kind 10 { ? ( __hd_has_token b vs vl `100-continue` ) { = . f expect100 T } {} } {}
        ( vec_push [i] hs kind )
        ( vec_push [i] hs ns )
        ( vec_push [i] hs nl )
        ( vec_push [i] hs vs )
        ( vec_push [i] hs vl )
        = . f nhdr + . f nhdr 1
    }
    ^ @ !__HdFields i { F 400 }
}

@ __hd_method ( Slice u ) b i off i len → i {
    ? == len 3 {
        ? ( __hd_eq b off len `GET` ) { ^ 1 } {}
        ? ( __hd_eq b off len `PUT` ) { ^ 4 } {}
        ^ 0
    } {}
    ? == len 4 {
        ? ( __hd_eq b off len `POST` ) { ^ 3 } {}
        ? ( __hd_eq b off len `HEAD` ) { ^ 2 } {}
        ^ 0
    } {}
    ? == len 6 { ? ( __hd_eq b off len `DELETE` ) { ^ 5 } {} ^ 0 } {}
    ? == len 7 {
        ? ( __hd_eq b off len `OPTIONS` ) { ^ 6 } {}
        ? ( __hd_eq b off len `CONNECT` ) { ^ 8 } {}
        ^ 0
    } {}
    ? == len 5 {
        ? ( __hd_eq b off len `PATCH` ) { ^ 7 } {}
        ? ( __hd_eq b off len `TRACE` ) { ^ 9 } {}
        ^ 0
    } {}
    ^ 0
}

// Case-sensitive span equality (methods are case-sensitive, §9.1).
@ __hd_eq ( Slice u ) b i off i len s lit → b {
    : ( Slice u ) l ( slice_of_str lit )
    ? != len ( slice_len [u] l ) { ^ F } {}
    : ~ i k 0
    ~ < k len {
        ? != ( slice_byte b + off k ) ( slice_byte l k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// `HTTP/1.` DIGIT at `p` → the minor version, or -1.
@ __hd_version ( Slice u ) b i p → i {
    ? ! ( __hd_eq b p 7 `HTTP/1.` ) { ^ -1 } {}
    : i d ( slice_byte b + p 7 )
    ? | < d 48 > d 57 { ^ -1 } {}
    ^ - d 48
}

// A byte of a reg-name (RFC 3986 3.2.2): unreserved or sub-delims (`%`
// starts a pct-encoding, checked by the caller).
// unreserved / sub-delims (RFC 3986): ALPHA DIGIT -._~ !$&'()*+,;=
inline @ __hd_reg_byte i c → b { ^ ( __hd_in c 3170393202611978240 5188146764422578174 ) }

// Is b[off..off+len) an authority as Host carries one: uri-host
// [ ":" port ] (RFC 9110 7.2), maybe empty? The host is a reg-name (its
// `%` escapes whole) or an IP literal in brackets, the port digits only:
// no space, no `@` (userinfo), no `/`, no second colon outside brackets.
@ __hd_authority ( Slice u ) b i off i len → b {
    : i e + off len
    : ~ i k off
    ? & < k e == ( slice_byte b k ) 91 {
        // [ IPv6address / IPvFuture ]
        = k + k 1
        : i ls k
        ~ & < k e != ( slice_byte b k ) 93 { = k + k 1 }
        ? >= k e { ^ F } {}
        ? ! ( __hd_ip_literal b ls k ) { ^ F } {}
        = k + k 1
    } {
        ~ & < k e != ( slice_byte b k ) 58 {
            : i c ( slice_byte b k )
            ? == c 37 {
                ? > + k 3 e { ^ F } {}
                ? | < ( __hd_hex ( slice_byte b + k 1 ) ) 0 < ( __hd_hex ( slice_byte b + k 2 ) ) 0 { ^ F } {}
                = k + k 3
            } {
                ? ! ( __hd_reg_byte c ) { ^ F } {}
                = k + k 1
            }
        }
    }
    ? >= k e { ^ T } {}
    // the port
    ? != ( slice_byte b k ) 58 { ^ F } {}
    = k + k 1
    ~ < k e {
        : i d ( slice_byte b k )
        ? | < d 48 > d 57 { ^ F } {}
        = k + k 1
    }
    ^ T
}

// Is b[s..e) the inside of an IP-literal (RFC 3986 3.2.2)?
//   IPvFuture   = "v" 1*HEXDIG "." 1*( unreserved / sub-delims / ":" )
//   IPv6address = up to 8 groups of 1-4 hex digits, `::` once for a run
//                 of zero groups, the last 2 groups maybe an IPv4 address
@ __hd_ip_literal ( Slice u ) b i s i e → b {
    ? >= s e { ^ F } {}
    : i c0 | ( slice_byte b s ) 32
    ? == c0 118 {
        : ~ i k + s 1
        ~ & < k e >= ( __hd_hex ( slice_byte b k ) ) 0 { = k + k 1 }
        ? | == k + s 1 | >= k e != ( slice_byte b k ) 46 { ^ F } {}
        = k + k 1
        ? >= k e { ^ F } {}
        ~ < k e {
            : i c ( slice_byte b k )
            ? ! | == c 58 ( __hd_reg_byte c ) { ^ F } {}
            = k + k 1
        }
        ^ T
    } {}
    : ~ i k s
    : ~ i groups 0
    : ~ b gap F
    ? & < + k 1 e & == ( slice_byte b k ) 58 == ( slice_byte b + k 1 ) 58 {
        = gap T
        = k + k 2
    } {
        ? == ( slice_byte b k ) 58 { ^ F } {}
    }
    ~ < k e {
        : i gs k
        ~ & < k e & < - k gs 5 >= ( __hd_hex ( slice_byte b k ) ) 0 { = k + k 1 }
        ? & < k e == ( slice_byte b k ) 46 {
            // an IPv4 address ends it
            ? ! ( __hd_ipv4 b gs e ) { ^ F } {}
            = groups + groups 2
            = k e
            break
        } {}
        : i gl - k gs
        ? | == gl 0 > gl 4 { ^ F } {}
        = groups + groups 1
        ? >= k e { break } {}
        ? != ( slice_byte b k ) 58 { ^ F } {}
        = k + k 1
        ? & < k e == ( slice_byte b k ) 58 {
            ? gap { ^ F } {}
            = gap T
            = k + k 1
        } {
            ? >= k e { ^ F } {}  // a single trailing colon
        }
    }
    ? > groups 8 { ^ F } {}
    ^ ? gap < groups 8 == groups 8
}

// Is b[s..e) a dotted-decimal IPv4 address (four 0-255 parts, no
// leading zeros)?
@ __hd_ipv4 ( Slice u ) b i s i e → b {
    : ~ i k s
    : ~ i parts 0
    ~ T {
        : i ds k
        : ~ i v 0
        ~ & < k e & >= ( slice_byte b k ) 48 <= ( slice_byte b k ) 57 {
            = v + * v 10 - ( slice_byte b k ) 48
            = k + k 1
        }
        : i dl - k ds
        ? | | == dl 0 > dl 3 > v 255 { ^ F } {}
        ? & > dl 1 == ( slice_byte b ds ) 48 { ^ F } {}
        = parts + parts 1
        ? >= k e { break } {}
        ? | != ( slice_byte b k ) 46 >= parts 4 { ^ F } {}
        = k + k 1
    }
    ^ == parts 4
}

@ __hd_hex i c → i {
    ? & >= c 48 <= c 57 { ^ - c 48 } {}
    : i l | c 32
    ? & >= l 97 <= l 102 { ^ - l 87 } {}
    ^ -1
}

// An absolute-form target `http://authority/…` or `https://…`: where its
// authority starts, or -1 for any other form.
@ __hd_abs_authority ( Slice u ) b i ts i tl → i {
    ? & >= tl 7 ( hd_ci_eq b ts 7 `http://` ) { ^ + ts 7 } {}
    ? & >= tl 8 ( hd_ci_eq b ts 8 `https://` ) { ^ + ts 8 } {}
    ^ -1
}

// Parse the request head that ends at `end` (from hd_find_end). Leading
// empty lines before the request line are skipped (RFC 9112 §2.2).
@ hd_parse_request ( Slice u ) b i end ( Vec i ) hs → !ReqHead i {
    ( vec_clear [i] hs )
    : ~ i p 0
    ~ & < p end | == ( slice_byte b p ) 13 == ( slice_byte b p ) 10 { = p + p 1 }
    : i ms p
    ~ ( hd_tchar ( slice_byte b p ) ) { = p + p 1 }
    : i ml - p ms
    ? | == ml 0 != ( slice_byte b p ) 32 { ^ @ !ReqHead i { F 400 } } {}
    = p + p 1
    : i ts p
    ~ T {
        : i c ( slice_byte b p )
        ? | <= c 32 == c 127 { break } {}
        // a fragment is never part of a request-target (RFC 9112 3.2);
        // `%23` is a path's byte
        ? == c 35 { ^ @ !ReqHead i { F 400 } } {}
        = p + p 1
    }
    : i tl - p ts
    ? | == tl 0 != ( slice_byte b p ) 32 { ^ @ !ReqHead i { F 400 } } {}
    = p + p 1
    : i minor ( __hd_version b p )
    ? < minor 0 {
        // HTTP/2.0 and the like in a request line
        ? ( __hd_eq b p 5 `HTTP/` ) { ^ @ !ReqHead i { F 505 } } {}
        ^ @ !ReqHead i { F 400 }
    } {}
    = p + p 8
    ? | != ( slice_byte b p ) 13 != ( slice_byte b + p 1 ) 10 { ^ @ !ReqHead i { F 400 } } {}
    = p + p 2
    ?? ( __hd_fields b p end hs T ) {
        F st → { ^ @ !ReqHead i { F st } }
        T f → {
            ? . f te_other { ^ @ !ReqHead i { F 501 } } {}
            // Both framings: the message is refused, not guessed (§6.3 ¶3)
            ? & . f chunked >= . f clen 0 { ^ @ !ReqHead i { F 400 } } {}
            ? & . f chunked == minor 0 { ^ @ !ReqHead i { F 400 } } {}
            ? & >= minor 1 < . f host_off 0 { ^ @ !ReqHead i { F 400 } } {}
            ? & >= . f host_off 0 ! ( __hd_authority b . f host_off . f host_len ) { ^ @ !ReqHead i { F 400 } } {}
            // An absolute-form target's authority is the request's, the
            // Host field notwithstanding (RFC 9112 3.2.2); what goes on
            // is its origin form.
            : ~ i host_off . f host_off
            : ~ i host_len . f host_len
            : ~ i p_off ts
            : i ab ( __hd_abs_authority b ts tl )
            ? >= ab 0 {
                : i te + ts tl
                : ~ i q ab
                ~ & < q te & != ( slice_byte b q ) 47 & != ( slice_byte b q ) 63 != ( slice_byte b q ) 35 { = q + q 1 }
                // an http(s) URI's host is never empty (RFC 9110 4.2.1)
                ? | | == q ab == ( slice_byte b ab ) 58 ! ( __hd_authority b ab - q ab ) { ^ @ !ReqHead i { F 400 } } {}
                = host_off ab
                = host_len - q ab
                = p_off q
            } {}
            : b close | . f conn_close & == minor 0 ! . f conn_keep
            : b upgrade & . f conn_upgrade . f has_upgrade
            ^ @ !ReqHead i { T @ ReqHead {
                    . f end ( __hd_method b ms ml ) ms ml ts tl p_off minor
                    host_off host_len . f clen . f chunked close upgrade . f expect100 . f nhdr
                } }
        }
    }
}

// Parse a response head ending at `end`.
@ hd_parse_response ( Slice u ) b i end ( Vec i ) hs → !RespHead i {
    ( vec_clear [i] hs )
    : i minor ( __hd_version b 0 )
    ? | < minor 0 != ( slice_byte b 8 ) 32 { ^ @ !RespHead i { F 502 } } {}
    : i d0 - ( slice_byte b 9 ) 48
    : i d1 - ( slice_byte b 10 ) 48
    : i d2 - ( slice_byte b 11 ) 48
    ? | | | < d0 1 > d0 5 | < d1 0 > d1 9 | < d2 0 > d2 9 { ^ @ !RespHead i { F 502 } } {}
    : i status + + * d0 100 * d1 10 d2
    // SP and a reason-phrase (HTAB, SP, visible bytes; maybe empty), or
    // straight CRLF as some servers send it
    : ~ i p 12
    : i sp ( slice_byte b p )
    ? & != sp 32 != sp 13 { ^ @ !RespHead i { F 502 } } {}
    ~ & < p end != ( slice_byte b p ) 13 {
        : i c ( slice_byte b p )
        ? & < c 32 != c 9 { ^ @ !RespHead i { F 502 } } {}
        ? == c 127 { ^ @ !RespHead i { F 502 } } {}
        = p + p 1
    }
    ? | >= + p 1 end != ( slice_byte b + p 1 ) 10 { ^ @ !RespHead i { F 502 } } {}
    = p + p 2
    ?? ( __hd_fields b p end hs F ) {
        F _ → { ^ @ !RespHead i { F 502 } }
        T f → {
            // chunked wins over a Content-Length the upstream also sent
            // (§6.3 ¶3); the length is dropped, never forwarded
            : i clen ? . f chunked -1 . f clen
            : b close | . f conn_close & == minor 0 ! . f conn_keep
            ^ @ !RespHead i { T @ RespHead {
                    . f end status minor clen . f chunked close & == status 101 . f has_upgrade . f nhdr . f te_other
                } }
        }
    }
}

// Accessors over the header table.
@ hd_kind ( Vec i ) hs i k → i { ^ ( vec_at [i] hs * k 5 ) }

@ hd_name_off ( Vec i ) hs i k → i { ^ ( vec_at [i] hs + * k 5 1 ) }

@ hd_name_len ( Vec i ) hs i k → i { ^ ( vec_at [i] hs + * k 5 2 ) }

@ hd_value_off ( Vec i ) hs i k → i { ^ ( vec_at [i] hs + * k 5 3 ) }

@ hd_value_len ( Vec i ) hs i k → i { ^ ( vec_at [i] hs + * k 5 4 ) }

// The first field of `kind`, or -1.
@ hd_find ( Vec i ) hs i kind → i {
    : i n / ( vec_len [i] hs ) 5
    : ~ i k 0
    ~ < k n {
        ? == ( vec_at [i] hs * k 5 ) kind { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// Two ranges of `b` hold the same field name, ignoring ASCII case.
@ __hd_same_ci ( Slice u ) b i x i y i len → b {
    : ~ i k 0
    ~ < k len {
        : ~ i c ( slice_byte b + x k )
        : ~ i d ( slice_byte b + y k )
        ? & >= c 65 <= c 90 { = c + c 32 } {}
        ? & >= d 65 <= d 90 { = d + d 32 } {}
        ? != c d { ^ F } {}
        = k + k 1
    }
    ^ T
}

// The field names Connection lists — every Connection field's tokens,
// as (offset, length) pairs into `toks`, found once per head so that
// checking a field against them costs a comparison per name, not a scan
// of the list. F: more than hd_max_conn_tokens (no client names that
// many; a head that does is refused rather than costing a scan apiece).
@ hd_max_conn_tokens → i { ^ 32 }

@ hd_conn_tokens ( Slice u ) b ( Vec i ) hs i n ( Vec i ) toks → b {
    ( vec_clear [i] toks )
    : ~ i j 0
    ~ < j n {
        ? == ( hd_kind hs j ) ( hd_kind_connection ) {
            : i ve + ( hd_value_off hs j ) ( hd_value_len hs j )
            : ~ i p ( hd_value_off hs j )
            ~ < p ve {
                : ~ i q p
                ~ & < q ve ( hd_tchar ( slice_byte b q ) ) { = q + q 1 }
                ? > q p {
                    ? >= ( vec_len [i] toks ) * 2 ( hd_max_conn_tokens ) { ^ F } {}
                    ( vec_push [i] toks p )
                    ( vec_push [i] toks - q p )
                    = p q
                } {
                    // one separator (`,`, OWS)
                    = p + p 1
                }
            }
        } {}
        = j + j 1
    }
    ^ T
}

// Is field `k` named in Connection (`toks`, from hd_conn_tokens)? Such a
// field belongs to this hop alone and is not forwarded (RFC 9110 7.6.1).
@ hd_conn_listed ( Slice u ) b ( Vec i ) hs ( Vec i ) toks i k → b {
    : i nt ( vec_len [i] toks )
    ? == nt 0 { ^ F } {}
    : i no ( hd_name_off hs k )
    : i nl ( hd_name_len hs k )
    : ~ i t 0
    ~ < t nt {
        ? & == ( vec_at [i] toks + t 1 ) nl ( __hd_same_ci b ( vec_at [i] toks t ) no nl ) { ^ T } {}
        = t + t 2
    }
    ^ F
}

// Does the request ask for OpenMetrics (its Accept field names the type)?
@ hd_accepts_openmetrics ( Slice u ) b ( Vec i ) hs i n → b {
    : ~ i k 0
    ~ < k n {
        ? ( hd_ci_eq b ( hd_name_off hs k ) ( hd_name_len hs k ) `accept` ) {
            ? ( string_contains ( string_from_slice b ( hd_value_off hs k ) ( hd_value_len hs k ) ) `application/openmetrics-text` ) { ^ T } {}
        } {}
        = k + k 1
    }
    ^ F
}

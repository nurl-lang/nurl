// stdlib/net/dnswire.nu — the DNS wire format (RFC 1035 §4), shared by the
// client (net/dnsclient.nu) and by servers (packages/dnsd).
//
// SANS-IO, like every module in net/: bytes in, numbers and bytes out. The
// message may come from anybody, so a read past its end is a number no
// field can hold (-1), never a panic, and every loop is bounded by the
// bytes in front of it or by what a name may be (255 bytes, 127 labels).
//
// The bodies use no raw memory and call nothing foreign: `nurl --certify`
// reads them whole, so a certificate of a program over them assumes none
// of them.
//
// A name on the wire is a list of labels, each a length byte (1 to 63) and
// its bytes, ended by a zero byte; or it ends in a compression pointer, two
// bytes whose top bits are 11, to a name earlier in the message (§4.1.4).
//
//   ( dns_byte        ( Vec u ) v i k )             → i  the byte at k, or -1
//   ( dns_u16         ( Vec u ) v i k )             → i  big-endian, or -1
//   ( dns_u32         ( Vec u ) v i k )             → i  big-endian, or -1
//   ( dns_put_u16     ( Vec u ) out i x )           → v
//   ( dns_put_u32     ( Vec u ) out i x )           → v
//   ( dns_set_u16     ( Vec u ) out i at i x )      → v  overwrite two bytes
//   ( dns_put_header  ( Vec u ) out i id i flags i qd i an i ns i ar ) → v
//   ( dns_fold        i c )                         → i  an ASCII letter in lower case
//   ( dns_name_skip   ( Vec u ) v i off i end )     → i  past the name at off, or -1
//   ( dns_label_name  ( Vec u ) v i off i end )     → i  the same, of a name with no pointer
//   ( dns_name_text   ( Vec u ) v i off )           → String  dotted, lower case; "" if malformed
//
// `end` is where the message ends: a buffer may hold several, and one
// message's length bytes must not reach into the next.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

// ── numbers of the protocol ─────────────────────────────────────

: i DNS_HEADER 12  // bytes of the header every message starts with

// Header flag bits (RFC 1035 §4.1.1; AD and CD: RFC 4035 §3).
: i DNS_QR 32768  // the message is a response
: i DNS_AA 1024  // the answer is authoritative
: i DNS_TC 512  // truncated
: i DNS_RD 256  // recursion desired
: i DNS_RA 128  // recursion available
: i DNS_CD 16  // checking disabled

: i DNS_TYPE_A 1
: i DNS_TYPE_NS 2
: i DNS_TYPE_CNAME 5
: i DNS_TYPE_SOA 6
: i DNS_TYPE_PTR 12
: i DNS_TYPE_MX 15
: i DNS_TYPE_TXT 16
: i DNS_TYPE_AAAA 28
: i DNS_TYPE_SRV 33
: i DNS_TYPE_OPT 41
: i DNS_TYPE_DS 43
: i DNS_TYPE_ANY 255
: i DNS_TYPE_CAA 257

: i DNS_CLASS_IN 1
: i DNS_CLASS_ANY 255

: i DNS_NOERROR 0
: i DNS_FORMERR 1
: i DNS_SERVFAIL 2
: i DNS_NXDOMAIN 3
: i DNS_NOTIMP 4
: i DNS_REFUSED 5
: i DNS_BADVERS 16  // RFC 6891 §6.1.3: its high bits go in the OPT record

// ── reads ───────────────────────────────────────────────────────

@ dns_byte ( Vec u ) v i k → i { ^ ?? ( vec_get [u] v k ) { T x → # i x F → -1 } }

@ dns_u16 ( Vec u ) v i k → i {
    : i hi ( dns_byte v k )
    : i lo ( dns_byte v + k 1 )
    ? | < hi 0 < lo 0 { ^ -1 } {}
    ^ | << hi 8 lo
}

@ dns_u32 ( Vec u ) v i k → i {
    : i hi ( dns_u16 v k )
    : i lo ( dns_u16 v + k 2 )
    ? | < hi 0 < lo 0 { ^ -1 } {}
    ^ | << hi 16 lo
}

// ── writes ──────────────────────────────────────────────────────

@ dns_put_u16 ( Vec u ) out i x → v {
    ( vec_push [u] out # u & >> x 8 255 )
    ( vec_push [u] out # u & x 255 )
}

@ dns_put_u32 ( Vec u ) out i x → v {
    ( dns_put_u16 out & >> x 16 65535 )
    ( dns_put_u16 out & x 65535 )
}

// Bytes `at` and `at + 1` of what is already written; past its end nothing.
@ dns_set_u16 ( Vec u ) out i at i x → v {
    : b _hi ( vec_set [u] out at # u & >> x 8 255 )
    : b _lo ( vec_set [u] out + at 1 # u & x 255 )
}

@ dns_put_header ( Vec u ) out i id i flags i qd i an i ns i ar → v {
    ( dns_put_u16 out id )
    ( dns_put_u16 out flags )
    ( dns_put_u16 out qd )
    ( dns_put_u16 out an )
    ( dns_put_u16 out ns )
    ( dns_put_u16 out ar )
}

// ── names ───────────────────────────────────────────────────────

// Names compare without regard to ASCII case (RFC 1035 §2.3.3, RFC 4343):
// the byte with a letter in lower case.
@ dns_fold i c → i { ^ ? & >= c 65 <= c 90 + c 32 c }

// The offset of the first byte after the name at `off`, or -1: a name that
// goes past `end`, holds a length byte that is no length, or is longer than
// 255 bytes. With `ptr` a pointer ends the name here, whatever it points
// at; without, it is an error.
@ _dns_name_end ( Vec u ) v i off i end b ptr → i {
    : ~ i k off
    : ~ i left 255
    ~ > left 0 {
        : i len ( dns_byte v k )
        ? | < len 0 >= k end { ^ -1 } {}
        ? == len 0 { ^ + k 1 } {}
        ? > len 63 {
            ? & & ptr >= len 192 < + k 1 end { ^ + k 2 } {}
            ^ -1
        } {}
        = k + + k 1 len
        = left - - left 1 len
    }
    ^ -1
}

@ dns_name_skip ( Vec u ) v i off i end → i { ^ ( _dns_name_end v off end T ) }

@ dns_label_name ( Vec u ) v i off i end → i { ^ ( _dns_name_end v off end F ) }

// One byte of a label as text: a dot, a backslash and what is no printable
// ASCII are escaped (`\.`, `\\`, `\DDD`, RFC 4343 §2.1), so two names give one
// text only when they are one name.
@ _dns_text_byte String out i c → v {
    ? | == c 46 == c 92 { ( string_push_char out 92 ) } {}
    ? & > c 32 < c 127 { ( string_push_char out c ) ^ } {}
    ( string_push_char out 92 )
    ( string_push_char out + 48 / c 100 )
    ( string_push_char out + 48 % / c 10 10 )
    ( string_push_char out + 48 % c 10 )
}

// The name at `off` as dotted text in lower case, without the final dot
// ("" for the root, and for anything malformed). A pointer is followed only
// to a place before every place the name was read from so far, so a loop is
// an error and the walk ends.
@ dns_name_text ( Vec u ) v i off → String {
    : String out ( string_new )
    : ~ i k off
    : ~ i floor off  // where the part being read started: a pointer goes below it
    : ~ i left 255
    ~ > left 0 {
        : i len ( dns_byte v k )
        ? == len 0 { ^ out } {}
        ? >= len 192 {
            : i lo ( dns_byte v + k 1 )
            : i to | << & len 63 8 lo
            ? | < lo 0 >= to floor { ^ ( string_new ) } {}
            = k to
            = floor to
        } {
            ? | | < len 0 > len 63 >= + k len ( vec_len [u] v ) { ^ ( string_new ) } {}
            ? > ( string_len out ) 0 { ( string_push_char out 46 ) } {}
            : ~ i j 1
            ~ <= j len {
                ( _dns_text_byte out ( dns_fold ( dns_byte v + k j ) ) )
                = j + j 1
            }
            = k + + k 1 len
            = left - - left 1 len
        }
    }
    ^ ( string_new )
}

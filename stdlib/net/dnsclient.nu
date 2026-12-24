// stdlib/net/dnsclient.nu — the stub resolver, as pure logic (plan A1a).
//
// Builds an A-record query and reads the answer back out of the raw
// response bytes. SANS-IO like every module in net/: no sockets, no
// clocks, no FFI — the caller owns the UDP round trip (the unikernel's
// socket shim sends the query to the DHCP-learned server; a test hands
// in canned bytes). What this module owns is exactly the two things
// that can be gotten wrong offline: the wire encoding of a question,
// and the defensive walk of a response that arrived from a network
// this stack does not trust.
//
// Scope, stated (the plan's stub-resolver limitations):
//   - A records over UDP. No AAAA (the stack has no IPv6), no MX/TXT.
//   - A truncated response (TC bit) is an ERROR, not a TCP retry.
//   - CNAME chains are followed WITHIN the one response message, up to
//     a small bound — a resolver that answers "www.x is an alias and I
//     did not include the address" answers nothing.
//   - Compression pointers are followed only backwards, because a
//     pointer loop in a hostile response must be an error, not a hang
//     (the same rule net_tcp_fuzz pins for TCP options).
//
// The wire format itself (bounds-checked reads, names, the header) is
// net/dnswire.nu, which a DNS server shares.
//
// Every reader here treats the response as HOSTILE: lengths are
// checked before every read, pointers are bounded, and label lengths
// above 63 (the wire maximum) are refused.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/net/dnswire.nu`

: | DnsErr {
    DnsBadName  // the queried name cannot be encoded (empty / too long)
    DnsShort  // response ends before a field it promised
    DnsWrongId  // response id does not match the query's
    DnsNotResponse  // QR bit says this is a question, not an answer
    DnsTruncated  // TC bit — the answer did not fit UDP (no TCP retry in v1)
    DnsRcode  // server said NXDOMAIN / SERVFAIL / …
    DnsBadLabel  // label length above 63, or a compression-pointer loop
    DnsNoAnswer  // a well-formed response with no usable A record
}

@ dns_err_name DnsErr e → s {
    ^ ?? e {
        DnsBadName → `bad-name`
        DnsShort → `short`
        DnsWrongId → `wrong-id`
        DnsNotResponse → `not-a-response`
        DnsTruncated → `truncated`
        DnsRcode → `server-error`
        DnsBadLabel → `bad-label`
        DnsNoAnswer → `no-answer`
    }
}

// qtype/qclass constants — the two this module speaks.
@ dns_qtype_a → i { ^ DNS_TYPE_A }

@ dns_qtype_cname → i { ^ DNS_TYPE_CNAME }

@ dns_class_in → i { ^ DNS_CLASS_IN }

// ── the question ────────────────────────────────────────────────

// Encode `name` ("www.example.com") as DNS labels into `out`.
// Refuses an empty name, an empty label (".." or a leading/trailing
// dot), a label over 63 bytes, or a total encoding over 255.
@ __dns_push_qname ( Vec u ) out s name → b {
    : i n ( nurl_str_len name )
    ? | == n 0 > n 253 { ^ F } {}
    : ~ i start 0
    : ~ i k 0
    ~ <= k n {
        : b at_end == k n
        : ~ b dot F
        ? ! at_end { ? == ( nurl_str_at name n k ) 46 { = dot T } {} } {}
        ? | at_end dot {
            : i llen - k start
            ? | == llen 0 > llen 63 { ^ F } {}
            ( vec_push [u] out # u llen )
            : ~ i j start
            ~ < j k { ( vec_push [u] out # u ( nurl_str_at name n j ) ) = j + j 1 }
            = start + k 1
        } {}
        = k + k 1
    }
    ( vec_push [u] out # u 0 )
    ^ T
}

// One A-record question, RD (recursion desired) set — this is a STUB
// resolver: the server does the walking, exactly what a DHCP-announced
// resolver is for.
@ dns_build_query i id s name → !( Vec u ) DnsErr {
    : ( Vec u ) out ( vec_new [u] )
    ( dns_put_header out id DNS_RD 1 0 0 0 )
    ? ! ( __dns_push_qname out name ) {
        ^ @ !( Vec u ) DnsErr { F # DnsErr DnsBadName }
    } {}
    ( dns_put_u16 out DNS_TYPE_A )
    ( dns_put_u16 out DNS_CLASS_IN )
    ^ @ !( Vec u ) DnsErr { T out }
}

// ── the response ────────────────────────────────────────────────

// Parse a response to `dns_build_query id name`: verify the envelope,
// then walk the answer records collecting A addresses for `name`,
// following CNAMEs that appear in the same message. Returns the
// addresses as u32s (host order), in answer order.
@ dns_parse_a ( Vec u ) resp i id s qname → !( Vec i ) DnsErr {
    : i n ( vec_len [u] resp )
    ? < n DNS_HEADER { ^ @ !( Vec i ) DnsErr { F # DnsErr DnsShort } } {}
    ? != ( dns_u16 resp 0 ) id { ^ @ !( Vec i ) DnsErr { F # DnsErr DnsWrongId } } {}
    : i flags ( dns_u16 resp 2 )
    ? == & flags DNS_QR 0 { ^ @ !( Vec i ) DnsErr { F # DnsErr DnsNotResponse } } {}
    ? != & flags DNS_TC 0 { ^ @ !( Vec i ) DnsErr { F # DnsErr DnsTruncated } } {}
    ? != & flags 15 0 { ^ @ !( Vec i ) DnsErr { F # DnsErr DnsRcode } } {}
    : i qd ( dns_u16 resp 4 )
    : i an ( dns_u16 resp 6 )
    // past the question section
    : ~ i off DNS_HEADER
    : ~ i qi 0
    : ~ b bad F
    ~ && < qi qd ! bad {
        = off ( dns_name_skip resp off n )
        ? < off 0 { = bad T } { = off + off 4 }
        = qi + qi 1
    }
    ? | bad > off n { ^ @ !( Vec i ) DnsErr { F # DnsErr DnsShort } } {}
    // The name we are currently hunting: starts as the query name,
    // reassigned when a CNAME for it appears. Owned copy per hop.
    : ~ String want ( string_new )
    {
        // the query name once in the form dns_name_text gives the others:
        // lower case, odd bytes escaped. A dot of it parts two labels, as
        // __dns_push_qname reads it.
        : i qn ( nurl_str_len qname )
        : ~ i qk 0
        ~ < qk qn {
            : i c ( nurl_str_at qname qn qk )
            ? == c 46 { ( string_push_char want c ) } { ( _dns_text_byte want ( dns_fold c ) ) }
            = qk + qk 1
        }
    }
    : ( Vec i ) out ( vec_new [i] )
    // Two passes over the answers per CNAME hop would be quadratic in
    // a hostile message; one pass suffices because a conforming
    // response lists the CNAME before the records it aliases to —
    // and a message that does not simply answers DnsNoAnswer.
    : ~ i ai 0
    : ~ b fail F
    ~ && < ai an ! fail {
        : String rname ( dns_name_text resp off )
        ? == ( string_len rname ) 0 { = fail T } {
            = off ( dns_name_skip resp off n )
            ? | < off 0 > + off 10 n { = fail T } {
                : i rtype ( dns_u16 resp off )
                : i rdlen ( dns_u16 resp + off 8 )
                : i rdoff + off 10
                = off + rdoff rdlen
                ? | < rdlen 0 > off n { = fail T } {
                    ? ( nurl_str_eq ( string_data rname ) ( string_data want ) ) {
                        ? && == rtype ( dns_qtype_a ) == rdlen 4 {
                            ( vec_push [i] out ( dns_u32 resp rdoff ) )
                        } {
                            ? == rtype ( dns_qtype_cname ) {
                                : String target ( dns_name_text resp rdoff )
                                ? > ( string_len target ) 0 {
                                    = want target
                                } {}
                            } {}
                        }
                    } {}
                }
            }
        }
        = ai + ai 1
    }
    ? fail {
        ^ @ !( Vec i ) DnsErr { F # DnsErr DnsBadLabel }
    } {}
    ? == ( vec_len [i] out ) 0 {
        ^ @ !( Vec i ) DnsErr { F # DnsErr DnsNoAnswer }
    } {}
    ^ @ !( Vec i ) DnsErr { T out }
}

// packages/dnsd/src/query.nu — a request, read.
//
// The request is `len` bytes of a buffer that may hold others beside it:
// every read here stays inside them. What is learnt goes into a Vec of
// numbers, `a`, that the answer (answer.nu) goes on with.

$ `stdlib/core/vec.nu`
$ `stdlib/net/dnswire.nu`
$ `nums.nu`

: i A_ID 0
: i A_FLAGS 1  // the request's
: i A_BASE 2  // where the response starts in the output
: i A_LIMIT 3  // how many bytes it may have, without an OPT record
: i A_QTYPE 4
: i A_QCLASS 5
: i A_NAME 6  // where the question's name is in the request's buffer,
: i A_NAMELEN 7  // its bytes, the final zero included, or 0: no question was read
: i A_EDNS 8  // 1 when the request has an OPT record
: i A_DO 9  // its DO bit (RFC 3225)
: i A_SIZE 10  // the largest UDP response its sender takes
: i A_RCODE 11
: i A_AA 12
: i A_TC 13
: i A_AN 14  // records in the answer section,
: i A_NS 15  // the authority section
: i A_AR 16  // and the additional section, without the OPT record
: i A_ZONE 17  // the zone that answered, or -1
: i A_SELF 18  // the node of the name being looked up, whether it exists or not; or -1
: i A_NODE 19  // the same, or -1 when it does not exist
: i A_ENCL 20  // the longest name at or above it that exists
: i A_OWNER 21  // where in the response that name is
: i A_KIND 22  // what the response says, for rate limiting: the node it is about, below -15 no such name in a zone, else an error
: i A_SLOTS 23

: i DROP -1  // no response at all

: i UDP_SIZE 1232  // the largest UDP response (DNS Flag Day 2020)
: i UDP_PLAIN 512  // without EDNS (RFC 1035 §4.2.1)
: i OPT_LEN 11  // bytes of the OPT record a response carries

@ answer_state → ( Vec i ) {
    : ( Vec i ) a ( vec_new [i] )
    ( zeros a A_SLOTS )
    ^ a
}

// Are the bytes from `from` to `end` whole EDNS options? None of them
// changes an answer here.
@ _options_ok ( Vec u ) q i from i end → b {
    : ~ i at from
    ~ <= + at 4 end { = at + + at 4 ( dns_u16 q + at 2 ) }
    ^ == at end
}

// The OPT record whose fixed part is at `at` (RFC 6891 §6.1.2) and which
// ends at `end`.
@ _take_opt ( Vec u ) q i at i end ( Vec i ) a → i {
    ? | != ( num a A_EDNS ) 0 ! ( _options_ok q + at 10 end ) { ^ DNS_FORMERR } {}
    ( put a A_EDNS 1 )
    : i size ( dns_u16 q + at 2 )
    ( put a A_SIZE ? < size UDP_PLAIN UDP_PLAIN size )
    ( put a A_DO & >> ( dns_u16 q + at 6 ) 15 1 )
    ^ ? == ( dns_byte q + at 5 ) 0 DNS_NOERROR DNS_BADVERS
}

// The records after the question: `count` of them from `from` to `end`.
// Only an OPT record means anything to this server.
@ _read_extra ( Vec u ) q i from i end i count ( Vec i ) a → i {
    : ~ i at from
    : ~ i left count
    : ~ i rcode DNS_NOERROR
    ~ > left 0 {
        : b root == ( dns_byte q at ) 0
        : i fixed ( dns_name_skip q at end )
        ? | < fixed 0 > + fixed 10 end { ^ DNS_FORMERR } {}
        = at + + fixed 10 ( dns_u16 q + fixed 8 )
        ? > at end { ^ DNS_FORMERR } {}
        ? == ( dns_u16 q fixed ) DNS_TYPE_OPT {
            ? ! root { ^ DNS_FORMERR } {}
            : i r ( _take_opt q fixed at a )
            ? == r DNS_FORMERR { ^ r } {}
            = rcode r
        } {}
        = left - left 1
    }
    ^ rcode
}

// The question of a request whose header is sound.
@ _read_question ( Vec u ) q i at i end ( Vec i ) a → i {
    : i name + at DNS_HEADER
    : i after ( dns_label_name q name end )
    ? | < after 0 > + after 4 end { ^ DNS_FORMERR } {}
    ( put a A_NAME name )
    ( put a A_NAMELEN - after name )
    ( put a A_QTYPE ( dns_u16 q after ) )
    ( put a A_QCLASS ( dns_u16 q + after 2 ) )
    // a query brings no answers and no authority (RFC 1035 §4.1.1)
    ? != ( dns_u32 q + at 6 ) 0 { ^ DNS_FORMERR } {}
    ^ ( _read_extra q + after 4 end ( dns_u16 q + at 10 ) a )
}

// Read the request at `at`. DROP when it must have no response: it is too
// short to have a header, or is a response itself (two servers would answer
// each other for ever). Else the rcode so far.
@ read_request ( Vec u ) q i at i len ( Vec i ) a → i {
    ( zeros a A_SLOTS )
    ( put a A_SIZE UDP_PLAIN )
    ( put a A_ZONE -1 )
    ( put a A_NODE -1 )
    ? < len DNS_HEADER { ^ DROP } {}
    : i flags ( dns_u16 q + at 2 )
    ? != 0 & flags DNS_QR { ^ DROP } {}
    ( put a A_ID ( dns_u16 q at ) )
    ( put a A_FLAGS flags )
    // opcode QUERY is the only one served
    ? != 0 & flags 0x7800 { ^ DNS_NOTIMP } {}
    // one question, no more and no fewer (RFC 9619)
    ? != ( dns_u16 q + at 4 ) 1 { ^ DNS_FORMERR } {}
    ^ ( _read_question q at + at len a )
}

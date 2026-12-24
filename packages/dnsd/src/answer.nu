// packages/dnsd/src/answer.nu — the response to a request.
//
// `respond` is the server, but for its sockets: a zone image, the bytes of
// a request and the way it came in, the bytes of the response out. It
// allocates nothing (its Vecs are the caller's, used again for every
// request), asks nothing of the system, and its work is bounded by the
// name's length, the size of the response and the record sets it sends.
//
// The algorithm is RFC 1034 §4.3.2 with RFC 4592's wildcards. What a
// response holds beside the answer is what the protocol needs and no more:
// the SOA record of a negative answer (RFC 2308), the NS records of a
// referral and its glue (RFC 9471), an OPT record when the request had one
// (RFC 6891).

$ `stdlib/core/vec.nu`
$ `stdlib/net/dnswire.nu`
$ `nums.nu`
$ `zone.nu`
$ `query.nu`

: i MAX_CHAIN 16  // CNAME records followed in one answer
: i COMP_MAX 64  // numbers in `comp`: 32 names a response can point back to

// ── writing ─────────────────────────────────────────────────────

@ _here ( Vec i ) a ( Vec u ) out → i { ^ - ( vec_len [u] out ) ( num a A_BASE ) }

@ _fits ( Vec i ) a ( Vec u ) out → b { ^ <= ( _here a out ) ( num a A_LIMIT ) }

@ _count ( Vec i ) a i k i n → v { ( put a k + ( num a k ) n ) }

@ _put_data Zone z i at i n ( Vec u ) out → v {
    : ~ i k 0
    ~ < k n { ( vec_push [u] out # u ( z_data z + at k ) ) = k + k 1 }
}

@ _put_label Zone z i n ( Vec u ) out → v {
    : i at ( z_node z n N_AT )
    : i len ( z_name z at )
    : ~ i k 0
    ~ <= k len { ( vec_push [u] out # u ( z_name z + at k ) ) = k + k 1 }
}

// Where in the response the name of node `n` was written, or -1. `comp`
// holds pairs of a node and a place.
@ _written ( Vec i ) comp i n → i {
    : i len ( vec_len [i] comp )
    : ~ i k 0
    ~ < k len {
        ? == ( num comp k ) n { ^ ( num comp + k 1 ) } {}
        = k + k 2
    }
    ^ -1
}

// A pointer can say 14 bits (RFC 1035 §4.1.4).
@ _note ( Vec i ) comp i n i at → v {
    ? & < at 16384 < ( vec_len [i] comp ) COMP_MAX {
        ( vec_push [i] comp n )
        ( vec_push [i] comp at )
    } {}
}

// The name of node `n`, compressed. An ancestor has the smaller number, so
// the walk ends at the root.
@ put_name Zone z ( Vec i ) a ( Vec i ) comp i id ( Vec u ) out → v {
    : ~ i n id
    : ~ i seen -1
    ~ & < seen 0 > ( z_node z n N_LEN ) 1 {
        = seen ( _written comp n )
        ? < seen 0 {
            ( _note comp n ( _here a out ) )
            ( _put_label z n out )
            = n ( z_node z n N_PARENT )
        } {}
    }
    ? >= seen 0 { ( dns_put_u16 out | 0xC000 seen ) } { ( vec_push [u] out 0 ) }
}

// The names the question already holds: the name looked up, if it is a
// node, and those above it down to the zone's apex.
@ _note_question Zone z ( Vec i ) a ( Vec i ) comp → v {
    ( vec_clear [i] comp )
    : i end + DNS_HEADER ( num a A_NAMELEN )
    : ~ i n ? >= ( num a A_SELF ) 0 ( num a A_SELF ) ( num a A_ENCL )
    ~ & > ( z_node z n N_LEN ) 1 < ( vec_len [i] comp ) COMP_MAX {
        ( _note comp n - end ( z_node z n N_LEN ) )
        = n ( z_node z n N_PARENT )
    }
}

// Record `r` of `refs` after its owner's name. `ttl` stands in for its own
// unless it is negative.
@ _put_ref_body Zone z ( Vec i ) a ( Vec i ) comp i r i ttl ( Vec u ) out → v {
    : i at ( z_ref z r R_AT )
    : i pre ( z_ref z r R_PRE )
    ( _put_data z at 4 out )
    ? < ttl 0 { ( _put_data z + at 4 4 out ) } { ( dns_put_u32 out ttl ) }
    : i start ( vec_len [u] out )
    ( dns_put_u16 out 0 )
    ( _put_data z + at 8 pre out )
    ( put_name z a comp ( z_ref z r R_NAME ) out )
    ? >= ( z_ref z r R_NAME2 ) 0 { ( put_name z a comp ( z_ref z r R_NAME2 ) out ) } {}
    ( _put_data z + + at 8 pre ( z_ref z r R_TAIL ) out )
    ( dns_set_u16 out start - - ( vec_len [u] out ) start 2 )
}

// Set `s` whose records are bytes, its owner the name at `own`. F when it
// does not fit (what was written is then of no use).
@ _put_plain Zone z ( Vec i ) a i s i own ( Vec u ) out → b {
    : i len ( z_set z s S_LEN )
    ? > + ( _here a out ) len ( num a A_LIMIT ) { ^ F } {}
    : ~ i at ( vec_len [u] out )
    ( _put_data z ( z_set z s S_AT ) len out )
    // the records are stored as the question's name's
    : ~ i left ? == own DNS_HEADER 0 ( z_set z s S_COUNT )
    ~ > left 0 {
        ( dns_set_u16 out at | 0xC000 own )
        = at + + at 12 ( dns_u16 out + at 10 )
        = left - left 1
    }
    ^ T
}

@ _put_refs Zone z ( Vec i ) a ( Vec i ) comp i s i own ( Vec u ) out → b {
    : i first ( z_set z s S_AT )
    : i count ( z_set z s S_COUNT )
    : ~ i k 0
    ~ & < k count ( _fits a out ) {
        ( dns_put_u16 out | 0xC000 own )
        ( _put_ref_body z a comp + first k -1 out )
        = k + k 1
    }
    ^ ( _fits a out )
}

// Set `s`, its owner the name at `own` in the response, into the section
// that A slot `sect` counts. F when it does not fit.
@ put_set Zone z ( Vec i ) a ( Vec i ) comp i s i own i sect ( Vec u ) out → b {
    : b plain >= ( z_set z s S_LEN ) 0
    ( _count a sect ( z_set z s S_COUNT ) )
    ? plain { ^ ( _put_plain z a s own out ) } {}
    ^ ( _put_refs z a comp s own out )
}

// ── what a response can be ──────────────────────────────────────

// How many bytes the question takes in the response: 0 when it could not be read.
@ _question_len ( Vec i ) a → i { ^ ? > ( num a A_NAMELEN ) 0 + ( num a A_NAMELEN ) 4 0 }

// The answer does not fit: the question alone, with TC, so the client asks
// again over TCP.
@ _truncated ( Vec i ) a ( Vec u ) out → v {
    : b _t ( vec_truncate [u] out + + ( num a A_BASE ) DNS_HEADER ( _question_len a ) )
    ( put a A_TC 1 )
    ( put a A_AN 0 )
    ( put a A_NS 0 )
    ( put a A_AR 0 )
}

// Nothing of the type, or no such name: the zone's SOA record says how
// long that holds (RFC 2308 §3).
@ _negative Zone z ( Vec i ) a ( Vec i ) comp i rcode ( Vec u ) out → b {
    : i zi ( num a A_ZONE )
    ( put a A_AA 1 )
    ( put a A_RCODE rcode )
    ? == rcode DNS_NXDOMAIN { ( put a A_KIND - -16 zi ) } {}
    ( put_name z a comp ( z_zone z zi Z_APEX ) out )
    ( _put_ref_body z a comp ( z_zone z zi Z_SOA ) ( z_zone z zi Z_NEGTTL ) out )
    ( _count a A_NS 1 )
    ^ ( _fits a out )
}

// The records of set `s` with the name of node `n` as their owner, into the
// additional section. F when they do not fit; the response is then as
// before.
@ _put_glue_set Zone z ( Vec i ) a ( Vec i ) comp i n i s ( Vec u ) out → b {
    : i start ( vec_len [u] out )
    : i noted ( vec_len [i] comp )
    : i count ( z_set z s S_COUNT )
    : ~ i at ( z_set z s S_AT )
    : ~ i k 0
    ~ & < k count ( _fits a out ) {
        : i len + 10 | << ( z_data z + at 10 ) 8 ( z_data z + at 11 )
        ( put_name z a comp n out )
        ( _put_data z + at 2 len out )
        = at + + at 2 len
        = k + k 1
    }
    ? ( _fits a out ) { ( _count a A_AR count ) ^ T } {}
    : b _o ( vec_truncate [u] out start )
    : b _c ( vec_truncate [i] comp noted )
    ^ F
}

// The addresses of type `type` that node `from` holds for the name of `n`.
@ _put_glue Zone z ( Vec i ) a ( Vec i ) comp i n i from i type ( Vec u ) out → b {
    : i s ( z_find_set z from type )
    ? < s 0 { ^ T } {}
    ^ ( _put_glue_set z a comp n s out )
}

// The node whose records are those of the name of node `n`: itself, or the
// wildcard that stands for it when it does not exist, or -1. The addresses of
// a wildcard below a zone cut are glue like any other there: "whatever
// addresses are available" (RFC 1034 §4.3.2).
@ _holder Zone z i n → i {
    ? == 0 & ( z_node z n N_FLAGS ) N_INZONE { ^ -1 } {}
    ? ( z_exists z n ) { ^ n } {}
    : ~ i up n
    ~ & > up 0 ! ( z_exists z up ) { = up ( z_node z up N_PARENT ) }
    ^ ( z_node z up N_WILD )
}

// Every address of the name of node `n`. F when they do not all fit.
@ _put_addresses Zone z ( Vec i ) a ( Vec i ) comp i n i from ( Vec u ) out → b {
    : b four ( _put_glue z a comp n from DNS_TYPE_A out )
    : b six ( _put_glue z a comp n from DNS_TYPE_AAAA out )
    ^ & four six
}

// The addresses of the servers of set `s` that lie in this zone: those
// below the cut itself (`inside`), without which nobody can reach the
// child, or the others. F when one does not fit.
@ _glue Zone z ( Vec i ) a ( Vec i ) comp i cut i s b inside ( Vec u ) out → b {
    : i first ( z_set z s S_AT )
    : i end + first ( z_set z s S_COUNT )
    : ~ b ok T
    : ~ i r first
    ~ & ok < r end {
        : i n ( z_ref z r R_NAME )
        : i from ? == inside == ( z_node z n N_CUT ) cut ( _holder z n ) -1
        ? >= from 0 { = ok ( _put_addresses z a comp n from out ) } {}
        = r + r 1
    }
    ^ ok
}

// The records of set `s`, NS records of the cut, in the authority section.
// F when they do not fit.
@ _put_servers Zone z ( Vec i ) a ( Vec i ) comp i cut i s ( Vec u ) out → b {
    : i first ( z_set z s S_AT )
    : i end + first ( z_set z s S_COUNT )
    : ~ i r first
    ~ & < r end ( _fits a out ) {
        ( put_name z a comp cut out )
        ( _put_ref_body z a comp r -1 out )
        = r + r 1
    }
    ( _count a A_NS - end first )
    ^ ( _fits a out )
}

// The zone does not hold the name: the servers that do, and the glue. In a
// referral AA stays as it is: set only when a CNAME of this zone led here.
// Glue below the cut must be there or TC says it is not (RFC 9471 §3.1); a
// sibling's is given where there is room.
@ _referral Zone z ( Vec i ) a ( Vec i ) comp i cut ( Vec u ) out → b {
    ( put a A_KIND cut )
    : i s ( z_find_set z cut DNS_TYPE_NS )
    ? ! ( _put_servers z a comp cut s out ) { ^ F } {}
    ? ! ( _glue z a comp cut s T out ) { ^ F } {}
    : b _some ( _glue z a comp cut s F out )
    ^ T
}

// ── finding ─────────────────────────────────────────────────────

// Label k's place in the request, of a name of `nl` labels that ends at
// `end`, and the hash of the name from it on (hash_name filled `w`).
@ _label_at ( Vec i ) w i nl i k i end → i { ^ ? < k nl ( num w k ) - end 1 }

@ _hash_from ( Vec i ) w i nl i k → i { ^ ? < k nl ( num w + nl k ) HASH_SEED }

// The zone the name lies in: the one with the longest apex. Which label the
// apex starts at goes to A_ENCL. A DS record belongs to the zone above
// (RFC 4035 §3.1.4.1), so for it the name's own zone comes last.
@ _find_zone Zone z ( Vec u ) q ( Vec i ) a ( Vec i ) w i nl → i {
    : i end + ( num a A_NAME ) ( num a A_NAMELEN )
    : i first ? == ( num a A_QTYPE ) DNS_TYPE_DS 1 0
    : ~ i zi -1
    : ~ i k first
    ~ & < zi 0 <= k nl {
        : i at ( _label_at w nl k end )
        = zi ( z_find_zone z ( _hash_from w nl k ) q at - end at )
        ( put a A_ENCL k )
        = k + k 1
    }
    ? & < zi 0 > first 0 {
        = zi ( z_find_zone z ( _hash_from w nl 0 ) q ( _label_at w nl 0 end ) ( num a A_NAMELEN ) )
        ( put a A_ENCL 0 )
    } {}
    ^ zi
}

// Look the question's name up: A_ZONE, A_SELF, A_NODE, A_ENCL. F when no
// zone here holds it.
@ _locate Zone z ( Vec u ) q ( Vec i ) a ( Vec i ) w → b {
    : i nl ( hash_name q ( num a A_NAME ) w )
    : i end + ( num a A_NAME ) ( num a A_NAMELEN )
    : i zi ( _find_zone z q a w nl )
    ? < zi 0 { ^ F } {}
    : i apex ( num a A_ENCL )
    : i self ( z_find z ( hash_in ( _hash_from w nl 0 ) zi ) q ( num a A_NAME ) ( num a A_NAMELEN ) )
    : ~ i n ? ( z_exists z self ) self -1
    : ~ i k 1
    ~ & < n 0 < k apex {
        : i at ( _label_at w nl k end )
        : i up ( z_find z ( hash_in ( _hash_from w nl k ) zi ) q at - end at )
        = n ? ( z_exists z up ) up -1
        = k + k 1
    }
    ( put a A_ZONE zi )
    ( put a A_SELF self )
    ( put a A_NODE ? ( z_exists z self ) self -1 )
    ( put a A_ENCL ? < n 0 ( z_zone z zi Z_APEX ) n )
    ^ T
}

// The same of a name the zone's data gave as node `n`.
@ _go_to Zone z ( Vec i ) a i n → v {
    : ~ i up n
    ~ & > up 0 ! ( z_exists z up ) { = up ( z_node z up N_PARENT ) }
    ( put a A_SELF n )
    ( put a A_NODE ? ( z_exists z n ) n -1 )
    ( put a A_ENCL up )
}

// ── the answer ──────────────────────────────────────────────────

// The records of node `n` for the question's type, or that there are none.
// ANY gets one set of those the name has (RFC 8482 §4.1).
@ _final Zone z ( Vec i ) a ( Vec i ) comp i n ( Vec u ) out → b {
    : i t ( num a A_QTYPE )
    : i any ? > ( z_node z n N_SETS ) 0 ( z_node z n N_SET ) -1
    : i s ? == t DNS_TYPE_ANY any ( z_find_set z n t )
    ? < s 0 { ^ ( _negative z a comp DNS_NOERROR out ) } {}
    ( put a A_AA 1 )
    ^ ( put_set z a comp s ( num a A_OWNER ) A_AN out )
}

// Set `s` is a CNAME for the name looked up: write it and go to its target.
// T when the target is a name of this zone that was not here before (`seen`
// holds the owners so far).
@ _alias Zone z ( Vec i ) a ( Vec i ) comp i s ( Vec i ) seen ( Vec u ) out → b {
    : i target ( z_ref z ( z_set z s S_AT ) R_NAME )
    ( put a A_AA 1 )
    : i own ( num a A_OWNER )
    ( put a A_OWNER + ( _here a out ) 12 )
    ? ! ( put_set z a comp s own A_AN out ) { ^ F } {}
    : i at ( _written comp target )
    ? >= at 0 { ( put a A_OWNER at ) } {}
    ? | == 0 & ( z_node z target N_FLAGS ) N_INZONE ( _has seen target ) { ^ F } {}
    ( vec_push [i] seen target )
    ( _go_to z a target )
    ^ T
}

@ _has ( Vec i ) v i x → b {
    : i n ( vec_len [i] v )
    : ~ i k 0
    ~ < k n {
        ? == ( num v k ) x { ^ T } {}
        = k + k 1
    }
    ^ F
}

// The zone cut the name looked up is at or below, or -1. At the cut itself
// a DS record is this zone's (RFC 4035 §3.1.4.1).
@ _cut Zone z ( Vec i ) a → i {
    : i node ( num a A_NODE )
    : i cut ( z_node z ( num a A_ENCL ) N_CUT )
    ^ ? & == node cut == ( num a A_QTYPE ) DNS_TYPE_DS -1 cut
}

// Where the name's records are: its node, or the wildcard that stands for a
// name that does not exist (RFC 4592 §3.3.1), or -1.
@ _source Zone z ( Vec i ) a → i {
    : i node ( num a A_NODE )
    ^ ? >= node 0 node ( z_node z ( num a A_ENCL ) N_WILD )
}

// The CNAME set that answers for node `n`, or -1.
@ _alias_of Zone z ( Vec i ) a i n → i {
    : i t ( num a A_QTYPE )
    ? | == t DNS_TYPE_CNAME == t DNS_TYPE_ANY { ^ -1 } {}
    ^ ( z_find_set z n DNS_TYPE_CNAME )
}

// Follow the question to its end. F when the response does not fit.
@ _follow Zone z ( Vec i ) a ( Vec i ) comp ( Vec i ) seen ( Vec u ) out → b {
    ( vec_clear [i] seen )
    ( vec_push [i] seen ( num a A_SELF ) )
    ( put a A_OWNER DNS_HEADER )
    : ~ i hops 0
    ~ <= hops MAX_CHAIN {
        : i cut ( _cut z a )
        ? >= cut 0 { ^ ( _referral z a comp cut out ) } {}
        : i n ( _source z a )
        ? < n 0 { ^ ( _negative z a comp DNS_NXDOMAIN out ) } {}
        ( put a A_KIND n )
        : i s ( _alias_of z a n )
        ? < s 0 { ^ ( _final z a comp n out ) } {}
        // one more than are followed: the client has those before it
        ? == hops MAX_CHAIN { ^ ( _fits a out ) } {}
        ? ! ( _alias z a comp s seen out ) { ^ ( _fits a out ) } {}
        = hops + hops 1
    }
    ^ ( _fits a out )
}

// A type that names no record: a transfer (RFC 5936, RFC 1995: refused
// here), or one that is no question at all.
@ _meta i t → i {
    ? | == t 251 == t 252 { ^ DNS_REFUSED } {}
    ? | == t DNS_TYPE_OPT | == t 249 == t 250 { ^ DNS_FORMERR } {}
    ? | == t 253 == t 254 { ^ DNS_NOTIMP } {}
    ^ DNS_NOERROR
}

@ _answer Zone z ( Vec u ) q ( Vec i ) a ( Vec i ) w ( Vec i ) comp ( Vec u ) out → v {
    : i class ( num a A_QCLASS )
    : i meta ( _meta ( num a A_QTYPE ) )
    ? != meta DNS_NOERROR { ( put a A_RCODE meta ) ^ } {}
    : b ours ? | == class DNS_CLASS_IN == class DNS_CLASS_ANY ( _locate z q a w ) F
    ? ! ours { ( put a A_RCODE DNS_REFUSED ) ^ } {}
    ( _note_question z a comp )
    ? ! ( _follow z a comp w out ) { ( _truncated a out ) } {}
    // an answer to class ANY is never authoritative (RFC 1035 §6.2)
    ? == class DNS_CLASS_ANY { ( put a A_AA 0 ) } {}
}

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
    : i ours | * ( num a A_AA ) DNS_AA * ( num a A_TC ) DNS_TC
    ^ | | DNS_QR kept | ours & ( num a A_RCODE ) 15
}

@ _finish ( Vec i ) a ( Vec u ) out → v {
    : i base ( num a A_BASE )
    ( dns_set_u16 out + base 2 ( _flags a ) )
    ( dns_set_u16 out + base 4 ? > ( num a A_NAMELEN ) 0 1 0 )
    ( dns_set_u16 out + base 6 ( num a A_AN ) )
    ( dns_set_u16 out + base 8 ( num a A_NS ) )
    ( dns_set_u16 out + base 10 + ( num a A_AR ) ( num a A_EDNS ) )
    ? != ( num a A_EDNS ) 0 { ( _put_opt a out ) } {}
}

@ _put_question ( Vec u ) q ( Vec i ) a ( Vec u ) out → v {
    : i at ( num a A_NAME )
    : i n ( _question_len a )
    : ~ i k 0
    ~ < k n { ( vec_push [u] out # u ( dns_byte q + at k ) ) = k + k 1 }
}

// How large the response may be: a TCP message, or what the client said it
// takes and this server sends over UDP.
@ _limit ( Vec i ) a b tcp → i {
    : i size ( num a A_SIZE )
    : i max ? tcp 65535 ? > size UDP_SIZE UDP_SIZE size
    ^ - max * OPT_LEN ( num a A_EDNS )
}

// The response to the `len` bytes at `at` of `q`, at the end of `out`: how
// many bytes it has, 0 for none. `a` is an answer_state; `w` and `comp` are
// scratch.
@ respond Zone z ( Vec u ) q i at i len b tcp ( Vec i ) a ( Vec i ) w ( Vec i ) comp ( Vec u ) out → i {
    : i rcode ( read_request q at len a )
    ? == rcode DROP { ^ 0 } {}
    ( put a A_BASE ( vec_len [u] out ) )
    ( put a A_LIMIT ( _limit a tcp ) )
    ( put a A_RCODE rcode )
    ( put a A_KIND -1 )
    ( dns_put_header out ( num a A_ID ) 0 0 0 0 0 )
    ( _put_question q a out )
    ? == rcode DNS_NOERROR { ( _answer z q a w comp out ) } {}
    ( _finish a out )
    ^ ( _here a out )
}

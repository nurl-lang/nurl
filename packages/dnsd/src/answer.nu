// packages/dnsd/src/answer.nu — the response to a request.
//
// `respond` is the server, but for its sockets: a zone image, the bytes of
// a request and the way it came in, the bytes of the response out. It
// allocates nothing (its Vecs are the caller's, used again for every
// request), asks nothing of the system, and its work is bounded by the
// name's length, the size of the response and the record sets it sends.
//
// The answer holds the records of the name and type asked for, when the zone
// has them; a response holds nothing beside them but an OPT record when the
// request had one (RFC 6891).

$ `stdlib/core/vec.nu`
$ `stdlib/net/dnswire.nu`
$ `nums.nu`
$ `zone.nu`
$ `query.nu`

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

// The answer does not fit: the question alone, with TC, so the client asks
// again over TCP.
@ _truncated ( Vec i ) a ( Vec u ) out → v {
    : b _t ( vec_truncate [u] out + + ( num a A_BASE ) DNS_HEADER + ( num a A_NAMELEN ) 4 )
    ( put a A_TC 1 )
    ( put a A_AN 0 )
    ( put a A_NS 0 )
    ( put a A_AR 0 )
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

// ── the answer ──────────────────────────────────────────────────

// The records the question asks for, when the zone holds them and answers
// for them itself. Everything else a zone can say (no such name or type,
// a referral, an alias, a wildcard) is SERVFAIL in this version. F when the
// response does not fit.
@ _exact Zone z ( Vec i ) a ( Vec i ) comp ( Vec u ) out → b {
    : i n ( num a A_NODE )
    : i s ? | < n 0 >= ( z_node z n N_CUT ) 0 -1 ( z_find_set z n ( num a A_QTYPE ) )
    ? < s 0 { ( put a A_RCODE DNS_SERVFAIL ) ^ T } {}
    ( put a A_AA 1 )
    ^ ( put_set z a comp s DNS_HEADER A_AN out )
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
    ? ! ( _exact z a comp out ) { ( _truncated a out ) } {}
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
    : i n ? > ( num a A_NAMELEN ) 0 + ( num a A_NAMELEN ) 4 0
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
    ( dns_put_header out ( num a A_ID ) 0 0 0 0 0 )
    ( _put_question q a out )
    ? == rcode DNS_NOERROR { ( _answer z q a w comp out ) } {}
    ( _finish a out )
    ^ ( _here a out )
}

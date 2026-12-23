// packages/dnsd/src/build.nu — from records to the image zone.nu reads.
//
// While zone files are read, a name is interned into `names`, `nodes` and
// `table` (its ancestors first, so a parent has the smaller number), and a
// record goes to `recs`, linked to its owner's node. `zone_compile` then
// checks a zone and writes its sets.

$ `stdlib/core/vec.nu`
$ `stdlib/net/dnswire.nu`
$ `nums.nu`
$ `zone.nu`

// Why a zone is refused. The text of each: zone_error_text (zonefile.nu).
: i E_NONE 0
: i E_SYNTAX 1
: i E_PAREN 2
: i E_QUOTE 3
: i E_ESCAPE 4
: i E_NAME 5
: i E_TTL 6
: i E_NO_TTL 7
: i E_CLASS 8
: i E_TYPE 9
: i E_TYPE_FORM 10
: i E_DIRECTIVE 11
: i E_INCLUDE 12
: i E_NO_OWNER 13
: i E_OUT_OF_ZONE 14
: i E_NUMBER 15
: i E_ADDRESS 16
: i E_STRING 17
: i E_HEX 18
: i E_BASE64 19
: i E_RDATA 20
: i E_RDATA_END 21
: i E_SIGNED 22
: i E_DNAME 23
: i E_NO_SOA 24
: i E_SOA_PLACE 25
: i E_SOA_TWICE 26
: i E_NO_NS 27
: i E_CNAME_OTHER 28
: i E_CNAME_TWICE 29
: i E_WILD_NS 30
: i E_SET_SIZE 31
: i E_ZONE_TWICE 32
: i E_CONTROL 33

: i REC 10  // numbers a record has while a zone is read
: i C_NODE 0
: i C_TYPE 1
: i C_TTL 2
: i C_AT 3  // its data in `rdata`: without the names a response may compress
: i C_PRE 4  // bytes before the first name; the whole data for a record with none
: i C_NAME 5  // -1: none
: i C_NAME2 6
: i C_TAIL 7
: i C_NEXT 8  // the owner's next record, -1 for the last
: i C_LINE 9

// What a response over TCP (RFC 1035 §4.2.2: 65535 bytes) can hold beside
// the header, the question's type and class, and an OPT record.
: i ROOM - 65535 + + 12 4 11

// ── growing tables ──────────────────────────────────────────────

@ _table_put ( Vec i ) table i h i n → v {
    : i mask - ( vec_len [i] table ) 1
    : ~ i slot & ( hash_slot h ) mask
    : ~ i left mask
    ~ & > left 0 != 0 ( num table slot ) {
        = slot & + slot 1 mask
        = left - left 1
    }
    ( put table slot | << ( hash_tag h ) 32 + n 1 )
}

// Room for `more` new names: the table stays at most half full. `hashes`
// holds each node's hash.
@ table_room ( Vec i ) table ( Vec i ) hashes i more → v {
    : i n ( vec_len [i] hashes )
    : ~ i size ( vec_len [i] table )
    ? & > size 0 <= * 2 + n more size { ^ } {}
    ? < size 1024 { = size 1024 } {}
    ~ > * 2 + n more size { = size * size 2 }
    ( zeros table size )
    : ~ i k 0
    ~ < k n {
        ( _table_put table ( num hashes k ) k )
        = k + k 1
    }
}

// ── names ───────────────────────────────────────────────────────

@ _same_name ( Vec u ) names i a ( Vec u ) nm i at i len → b {
    : ~ i k 0
    ~ < k len {
        ? != ( dns_fold ( dns_byte names + a k ) ) ( dns_fold ( dns_byte nm + at k ) ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ _node_find ( Vec u ) names ( Vec i ) nodes ( Vec i ) table i h ( Vec u ) nm i at i len → i {
    : i mask - ( vec_len [i] table ) 1
    : i tag ( hash_tag h )
    : ~ i slot & ( hash_slot h ) mask
    : ~ i left mask
    ~ >= left 0 {
        : i e ( num table slot )
        ? == e 0 { ^ -1 } {}
        : i n - & e 0xFFFFFFFF 1
        ? & == >> e 32 tag == ( num nodes + * n NODE N_LEN ) len {
            ? ( _same_name names ( num nodes + * n NODE N_AT ) nm at len ) { ^ n } {}
        } {}
        = slot & + slot 1 mask
        = left - left 1
    }
    ^ -1
}

@ _node_new ( Vec i ) nodes ( Vec i ) table ( Vec i ) hashes i h i at i len i parent i flags → i {
    : i n ( vec_len [i] hashes )
    ( vec_push [i] nodes at )
    ( vec_push [i] nodes len )
    ( vec_push [i] nodes parent )
    ( vec_push [i] nodes -1 )  // while a zone is read: its first record
    ( vec_push [i] nodes -1 )  // and its last
    ( vec_push [i] nodes -1 )
    ( vec_push [i] nodes -1 )
    ( vec_push [i] nodes flags )
    ( vec_push [i] hashes h )
    ( _table_put table h n )
    ^ n
}

// The node of the name `nm` (one checked name in wire form) in zone `zi`,
// made with every ancestor it lacks. The caller made room (table_room).
@ intern ( Vec u ) names ( Vec i ) nodes ( Vec i ) table ( Vec i ) hashes ( Vec u ) nm i zi ( Vec i ) w → i {
    : i nl ( hash_name nm 0 w )
    : i size ( vec_len [u] nm )
    // the longest suffix that is there: the name from label k on
    : ~ i k 0
    : ~ i found -1
    ~ & < found 0 <= k nl {
        : i at ? < k nl ( num w k ) - size 1
        : i h ( hash_in ? < k nl ( num w + nl k ) HASH_SEED zi )
        = found ( _node_find names nodes table h nm at - size at )
        = k + k 1
    }
    ? & >= found 0 == k 1 { ^ found } {}
    // the missing ones, shortest first; one copy of the bytes serves all
    : i base ( vec_len [u] names )
    : ~ i j 0
    ~ < j size { ( vec_push [u] names # u ( dns_byte nm j ) ) = j + j 1 }
    = j ? >= found 0 - k 2 nl
    : ~ i parent found
    ~ >= j 0 {
        : i at ? < j nl ( num w j ) - size 1
        : i h ( hash_in ? < j nl ( num w + nl j ) HASH_SEED zi )
        : i up & ( num nodes + * parent NODE N_FLAGS ) N_INZONE
        = parent ( _node_new nodes table hashes h + base at - size at parent up )
        = j - j 1
    }
    ^ parent
}

// ── records ─────────────────────────────────────────────────────

@ rec_get ( Vec i ) recs i r i f → i { ^ ( num recs + * r REC f ) }

// Byte `k` of the data at `at`, a letter of a name without its case: those
// from `fold` on are names.
@ _data_byte ( Vec u ) rdata i at i k i fold → i {
    : i c ( dns_byte rdata + at k )
    ^ ? < k fold c ( dns_fold c )
}

// Do two records hold the same data? Names compare without regard to case:
// those a response compresses as nodes, the others from byte `fold` on.
@ _rec_same ( Vec i ) recs ( Vec u ) rdata i a i b i fold → b {
    : i pre ( rec_get recs a C_PRE )
    : i tail ( rec_get recs a C_TAIL )
    ? != pre ( rec_get recs b C_PRE ) { ^ F } {}
    ? != tail ( rec_get recs b C_TAIL ) { ^ F } {}
    ? != ( rec_get recs a C_NAME ) ( rec_get recs b C_NAME ) { ^ F } {}
    ? != ( rec_get recs a C_NAME2 ) ( rec_get recs b C_NAME2 ) { ^ F } {}
    : i at ( rec_get recs a C_AT )
    : i bt ( rec_get recs b C_AT )
    : ~ i k 0
    ~ < k + pre tail {
        ? != ( _data_byte rdata at k fold ) ( _data_byte rdata bt k fold ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// The hash of record `r` (its last one, just pushed), for `dups`.
@ _rec_hash ( Vec i ) recs ( Vec u ) rdata i r i fold → i {
    : ~ i h HASH_SEED
    = h * ^^ h ( rec_get recs r C_NODE ) HASH_MUL
    = h * ^^ h ( rec_get recs r C_TYPE ) HASH_MUL
    = h * ^^ h ( rec_get recs r C_NAME ) HASH_MUL
    = h * ^^ h ( rec_get recs r C_NAME2 ) HASH_MUL
    : i at ( rec_get recs r C_AT )
    : i n + ( rec_get recs r C_PRE ) ( rec_get recs r C_TAIL )
    : ~ i k 0
    ~ < k n {
        = h * ^^ h ( _data_byte rdata at k fold ) HASH_MUL
        = k + k 1
    }
    ^ h
}

// Is record `r` there already (RFC 2181 §5: a set holds no record twice)?
// `dups` is a table as `table`, of records by _rec_hash.
@ _rec_known ( Vec i ) recs ( Vec u ) rdata ( Vec i ) dups i h i r i fold → b {
    : i mask - ( vec_len [i] dups ) 1
    : i tag ( hash_tag h )
    : ~ i slot & ( hash_slot h ) mask
    : ~ i left mask
    ~ >= left 0 {
        : i e ( num dups slot )
        ? == e 0 { ^ F } {}
        : i o - & e 0xFFFFFFFF 1
        ? & & == >> e 32 tag == ( rec_get recs o C_NODE ) ( rec_get recs r C_NODE )
        == ( rec_get recs o C_TYPE ) ( rec_get recs r C_TYPE ) {
            ? ( _rec_same recs rdata o r fold ) { ^ T } {}
        } {}
        = slot & + slot 1 mask
        = left - left 1
    }
    ^ F
}

// Take the record whose data was just written to `rdata` from `at` on; from
// its byte `fold` on it is names (rdata.nu's plain_from). One the set holds
// already is dropped.
@ rec_add ( Vec i ) nodes ( Vec i ) recs ( Vec u ) rdata ( Vec i ) dups ( Vec i ) dhashes i node i type i ttl i at i pre i name i name2 i line i fold → v {
    : i r / ( vec_len [i] recs ) REC
    ( vec_push [i] recs node )
    ( vec_push [i] recs type )
    ( vec_push [i] recs ttl )
    ( vec_push [i] recs at )
    ( vec_push [i] recs pre )
    ( vec_push [i] recs name )
    ( vec_push [i] recs name2 )
    ( vec_push [i] recs - - ( vec_len [u] rdata ) at pre )
    ( vec_push [i] recs -1 )
    ( vec_push [i] recs line )
    : i h ( _rec_hash recs rdata r fold )
    ? ( _rec_known recs rdata dups h r fold ) {
        : b _r ( vec_truncate [i] recs * r REC )
        : b _d ( vec_truncate [u] rdata at )
        ^
    } {}
    ( vec_push [i] dhashes h )
    ( _table_put dups h r )
    : i last ( num nodes + * node NODE N_SETS )
    ? < last 0 {
        ( put nodes + * node NODE N_SET r )
    } {
        ( put recs + * last REC C_NEXT r )
    }
    ( put nodes + * node NODE N_SETS r )
}

// ── a zone, whole ───────────────────────────────────────────────

// The first record of type `t` at `node`, from record `r` on; -1 for none.
@ _next_of ( Vec i ) recs i from i t → i {
    : ~ i r from
    ~ >= r 0 {
        ? == ( rec_get recs r C_TYPE ) t { ^ r } {}
        = r ( rec_get recs r C_NEXT )
    }
    ^ -1
}

@ _swap ( Vec i ) v i a i b → v {
    : i x ( num v a )
    ( put v a ( num v b ) )
    ( put v b x )
}

// The number at `at` of a heap of the first `end` numbers goes down to where
// none below it is larger.
@ _sift ( Vec i ) v i from i end → v {
    : ~ i at from
    ~ < + * 2 at 1 end {
        : i left + * 2 at 1
        : i child ? & < + left 1 end < ( num v left ) ( num v + left 1 ) + left 1 left
        ? < ( num v at ) ( num v child ) { ( _swap v at child ) } {}
        = at child
    }
}

@ _sort ( Vec i ) v → v {
    : i n ( vec_len [i] v )
    : ~ i k >> n 1
    ~ > k 0 {
        = k - k 1
        ( _sift v k n )
    }
    = k n
    ~ > k 1 {
        = k - k 1
        ( _swap v 0 k )
        ( _sift v 0 k )
    }
}

// A node's records into `order`, the first of them `head`: `type << 32 |
// record`, so by their types, and those of a type as they came.
@ _by_type ( Vec i ) recs i head ( Vec i ) order → v {
    ( vec_clear [i] order )
    : ~ i r head
    ~ >= r 0 {
        ( vec_push [i] order | << ( rec_get recs r C_TYPE ) 32 r )
        = r ( rec_get recs r C_NEXT )
    }
    ( _sort order )
}

// Where in `order` the records of the type at `from` end.
@ _run_end ( Vec i ) order i from → i {
    : i n ( vec_len [i] order )
    : i t >> ( num order from ) 32
    : ~ i k from
    ~ & < k n == >> ( num order k ) 32 t { = k + k 1 }
    ^ k
}

// Where in an answer a name must start for a pointer to reach it, whatever
// the question: 14 bits (RFC 1035 §4.1.4) less the header and the longest
// question.
: i REACH - 16384 + + 12 255 4

// How many bytes the name of node `id` takes in a response that has written
// the names in `seen` (answer.nu's put_name, `size` bytes into the answer).
@ _name_size ( Vec i ) nodes i id i size ( Vec i ) seen → i {
    : ~ i n id
    : ~ i bytes 0
    ~ > ( num nodes + * n NODE N_LEN ) 1 {
        ? ( _is_in seen n ) { ^ + bytes 2 } {}
        ? & < ( vec_len [i] seen ) 32 < + size bytes REACH { ( vec_push [i] seen n ) } {}
        : i up ( num nodes + * n NODE N_PARENT )
        = bytes + bytes - ( num nodes + * n NODE N_LEN ) ( num nodes + * up NODE N_LEN )
        = n up
    }
    ^ + bytes 1
}

@ _is_in ( Vec i ) v i x → b {
    : i n ( vec_len [i] v )
    : ~ i k 0
    ~ < k n {
        ? == ( num v k ) x { ^ T } {}
        = k + k 1
    }
    ^ F
}

// The bytes of `count` records of `refs` from `first` on in an answer for
// the name of node `owner`, compressed. `seen` is scratch.
@ _packed_size ( Vec i ) nodes ( Vec i ) refs i first i count i owner ( Vec i ) seen → i {
    ( vec_clear [i] seen )
    : i _o ( _name_size nodes owner 0 seen )
    : ~ i size 0
    : ~ i r first
    ~ < r + first count {
        = size + size + 12 ( num refs + * r REF R_PRE )
        = size + size ( _name_size nodes ( num refs + * r REF R_NAME ) size seen )
        : i second ( num refs + * r REF R_NAME2 )
        ? >= second 0 { = size + size ( _name_size nodes second size seen ) } {}
        = size + size ( num refs + * r REF R_TAIL )
        = r + r 1
    }
    ^ size
}

// The records `from` to `end` of `order`, all of one type, as a set of node
// `owner`'s. Its size in a response.
@ _write_set ( Vec i ) nodes ( Vec i ) recs ( Vec u ) rdata ( Vec i ) order i from i end i owner ( Vec i ) sets ( Vec u ) data ( Vec i ) refs ( Vec i ) seen → i {
    : i head & ( num order from ) 0xFFFFFFFF
    : i t ( rec_get recs head C_TYPE )
    : i ttl ( rec_get recs head C_TTL )
    : b plain < ( rec_get recs head C_NAME ) 0
    : i start ( vec_len [u] data )
    : i first / ( vec_len [i] refs ) REF
    : ~ i k from
    ~ < k end {
        : i r & ( num order k ) 0xFFFFFFFF
        : i at ( rec_get recs r C_AT )
        : i pre ( rec_get recs r C_PRE )
        : i tail ( rec_get recs r C_TAIL )
        ? plain {
            // the owner: a pointer to the question's name
            ( vec_push [u] data 192 )
            ( vec_push [u] data # u DNS_HEADER )
        } {
            ( vec_push [i] refs ( vec_len [u] data ) )
            ( vec_push [i] refs pre )
            ( vec_push [i] refs ( rec_get recs r C_NAME ) )
            ( vec_push [i] refs ( rec_get recs r C_NAME2 ) )
            ( vec_push [i] refs tail )
        }
        ( dns_put_u16 data t )
        ( dns_put_u16 data DNS_CLASS_IN )
        ( dns_put_u32 data ttl )
        ? plain { ( dns_put_u16 data + pre tail ) } {}
        ( copy_bytes rdata at + pre tail data )
        = k + k 1
    }
    : i size - ( vec_len [u] data ) start
    ( vec_push [i] sets t )
    ( vec_push [i] sets ttl )
    ( vec_push [i] sets - end from )
    ( vec_push [i] sets ? plain start first )
    ( vec_push [i] sets ? plain size -1 )
    ^ ? plain size ( _packed_size nodes refs first - end from owner seen )
}

// Every set of node `n`, whose records `order` holds. The first record of a
// set that no response can hold, or -1.
@ _write_sets ( Vec u ) names ( Vec i ) nodes ( Vec i ) recs ( Vec u ) rdata ( Vec i ) order i n ( Vec i ) sets ( Vec u ) data ( Vec i ) refs ( Vec i ) seen → i {
    // a wildcard's records answer for names of any length
    : i room - ROOM ? ( _is_wild names nodes n ) 255 ( num nodes + * n NODE N_LEN )
    : i count ( vec_len [i] order )
    : ~ i k 0
    ~ < k count {
        : i end ( _run_end order k )
        ? > ( _write_set nodes recs rdata order k end n sets data refs seen ) room { ^ & ( num order k ) 0xFFFFFFFF } {}
        = k end
    }
    ^ -1
}

// What may not stand together at one name. E_NONE, or why; `line` is a
// record of the name.
@ _check_node ( Vec u ) names ( Vec i ) nodes ( Vec i ) recs i n i apex → i {
    : i first ( num nodes + * n NODE N_SET )
    : i cname ( _next_of recs first DNS_TYPE_CNAME )
    ? >= cname 0 {
        ? != first cname { ^ E_CNAME_OTHER } {}
        ? >= ( _next_of recs ( rec_get recs cname C_NEXT ) DNS_TYPE_CNAME ) 0 { ^ E_CNAME_TWICE } {}
        ? >= ( rec_get recs cname C_NEXT ) 0 { ^ E_CNAME_OTHER } {}
    } {}
    ? & != n apex >= ( _next_of recs first DNS_TYPE_SOA ) 0 { ^ E_SOA_PLACE } {}
    ? & ( _is_wild names nodes n ) >= ( _next_of recs first DNS_TYPE_NS ) 0 { ^ E_WILD_NS } {}
    ^ E_NONE
}

// Is the name's first label `*`?
@ _is_wild ( Vec u ) names ( Vec i ) nodes i n → b {
    : i at ( num nodes + * n NODE N_AT )
    ^ & == ( dns_byte names at ) 1 == ( dns_byte names + at 1 ) 42
}

// The names of a zone that has all its records: which exist, where the
// cuts are, which have a child `*`. A parent has the smaller number, so
// one pass up and one pass down do.
@ _shape ( Vec u ) names ( Vec i ) nodes ( Vec i ) recs i n0 i n1 i apex → v {
    : ~ i n - n1 1
    ~ >= n n0 {
        : i f ( num nodes + * n NODE N_FLAGS )
        : b has >= ( num nodes + * n NODE N_SET ) 0
        ? | has != 0 & f N_EXISTS {
            ( put nodes + * n NODE N_FLAGS | f N_EXISTS )
            ? != n apex {
                : i p ( num nodes + * n NODE N_PARENT )
                ( put nodes + * p NODE N_FLAGS | ( num nodes + * p NODE N_FLAGS ) N_EXISTS )
                ? ( _is_wild names nodes n ) {
                    ( put nodes + * p NODE N_WILD n )
                } {}
            } {}
        } {}
        = n - n 1
    }
    = n + apex 1
    ~ < n n1 {
        ? != 0 & ( num nodes + * n NODE N_FLAGS ) N_INZONE {
            : i up ( num nodes + * ( num nodes + * n NODE N_PARENT ) NODE N_CUT )
            : b own >= ( _next_of recs ( num nodes + * n NODE N_SET ) DNS_TYPE_NS ) 0
            ( put nodes + * n NODE N_CUT ? >= up 0 up ? own n -1 )
        } {}
        = n + n 1
    }
}

// Check the zone whose nodes are `n0` on and write its sets. E_NONE, or
// why it is refused; the line it is about goes to the end of `w`, which is
// otherwise empty then.
@ zone_compile ( Vec u ) names ( Vec i ) nodes ( Vec i ) recs ( Vec u ) rdata i n0 i apex ( Vec i ) sets ( Vec u ) data ( Vec i ) refs ( Vec i ) w → i {
    : i n1 / ( vec_len [i] nodes ) NODE
    ( vec_clear [i] w )
    : i soa ( _next_of recs ( num nodes + * apex NODE N_SET ) DNS_TYPE_SOA )
    ? < soa 0 { ^ E_NO_SOA } {}
    : i soa2 ( _next_of recs ( rec_get recs soa C_NEXT ) DNS_TYPE_SOA )
    ? >= soa2 0 { ( vec_push [i] w ( rec_get recs soa2 C_LINE ) ) ^ E_SOA_TWICE } {}
    ? < ( _next_of recs ( num nodes + * apex NODE N_SET ) DNS_TYPE_NS ) 0 { ^ E_NO_NS } {}
    ( _shape names nodes recs n0 n1 apex )
    : ( Vec i ) order ( vec_new [i] )
    : ( Vec i ) seen ( vec_new [i] )
    : ~ i n n0
    ~ < n n1 {
        : i head ( num nodes + * n NODE N_SET )
        : i first / ( vec_len [i] sets ) SET
        ? >= head 0 {
            : i bad ( _check_node names nodes recs n apex )
            ? != bad E_NONE { ( vec_push [i] w ( rec_get recs head C_LINE ) ) ^ bad } {}
            ( _by_type recs head order )
            : i large ( _write_sets names nodes recs rdata order n sets data refs seen )
            ? >= large 0 { ( vec_push [i] w ( rec_get recs large C_LINE ) ) ^ E_SET_SIZE } {}
        } {}
        ( put nodes + * n NODE N_SET first )
        ( put nodes + * n NODE N_SETS - / ( vec_len [i] sets ) SET first )
        = n + n 1
    }
    ^ E_NONE
}

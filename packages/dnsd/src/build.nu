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
: i C_TYPE 1  // -1 once its set is written
: i C_TTL 2
: i C_AT 3  // its data in `rdata`: without the names a response may compress
: i C_PRE 4  // bytes before the first name; the whole data for a record with none
: i C_NAME 5  // -1: none
: i C_NAME2 6
: i C_TAIL 7
: i C_NEXT 8  // the owner's next record, -1 for the last
: i C_LINE 9

// The largest set a response over TCP can hold beside the header, the
// question and an OPT record (RFC 1035 §4.2.2: 65535 bytes).
: i SET_MAX - 65535 + + 12 259 11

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

// Do two records hold the same data? (Names compare as nodes, so without
// regard to case.)
@ _rec_same ( Vec i ) recs ( Vec u ) rdata i a i b → b {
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
        ? != ( dns_byte rdata + at k ) ( dns_byte rdata + bt k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// The hash of record `r` (its last one, just pushed), for `dups`.
@ _rec_hash ( Vec i ) recs ( Vec u ) rdata i r → i {
    : ~ i h HASH_SEED
    = h * ^^ h ( rec_get recs r C_NODE ) HASH_MUL
    = h * ^^ h ( rec_get recs r C_TYPE ) HASH_MUL
    = h * ^^ h ( rec_get recs r C_NAME ) HASH_MUL
    = h * ^^ h ( rec_get recs r C_NAME2 ) HASH_MUL
    : i at ( rec_get recs r C_AT )
    : i n + ( rec_get recs r C_PRE ) ( rec_get recs r C_TAIL )
    : ~ i k 0
    ~ < k n {
        = h * ^^ h ( dns_byte rdata + at k ) HASH_MUL
        = k + k 1
    }
    ^ h
}

// Is record `r` there already (RFC 2181 §5: a set holds no record twice)?
// `dups` is a table as `table`, of records by _rec_hash.
@ _rec_known ( Vec i ) recs ( Vec u ) rdata ( Vec i ) dups i h i r → b {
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
            ? ( _rec_same recs rdata o r ) { ^ T } {}
        } {}
        = slot & + slot 1 mask
        = left - left 1
    }
    ^ F
}

// Take the record whose data was just written to `rdata` from `at` on.
// One the set holds already is dropped.
@ rec_add ( Vec i ) nodes ( Vec i ) recs ( Vec u ) rdata ( Vec i ) dups ( Vec i ) dhashes i node i type i ttl i at i pre i name i name2 i line → v {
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
    : i h ( _rec_hash recs rdata r )
    ? ( _rec_known recs rdata dups h r ) {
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

// The set of the records of type `t` at a node, from record `from` on. Each
// record is taken off the list. E_NONE, or E_SET_SIZE.
@ _write_set ( Vec i ) nodes ( Vec i ) recs ( Vec u ) rdata i from i t ( Vec i ) sets ( Vec u ) data ( Vec i ) refs → i {
    : i ttl ( rec_get recs from C_TTL )
    : b plain < ( rec_get recs from C_NAME ) 0
    : i start ( vec_len [u] data )
    : i first / ( vec_len [i] refs ) REF
    : ~ i count 0
    : ~ i size 0
    : ~ i r from
    ~ >= r 0 {
        ? == ( rec_get recs r C_TYPE ) t {
            : i at ( rec_get recs r C_AT )
            : i pre ( rec_get recs r C_PRE )
            : i tail ( rec_get recs r C_TAIL )
            : i n1 ( rec_get recs r C_NAME )
            : i n2 ( rec_get recs r C_NAME2 )
            ? plain {
                // the owner: a pointer to the question's name
                ( vec_push [u] data 192 )
                ( vec_push [u] data # u DNS_HEADER )
            } {
                ( vec_push [i] refs ( vec_len [u] data ) )
                ( vec_push [i] refs pre )
                ( vec_push [i] refs n1 )
                ( vec_push [i] refs n2 )
                ( vec_push [i] refs tail )
                = size + size + ( num nodes + * n1 NODE N_LEN ) ( num nodes + * n2 NODE N_LEN )
            }
            ( dns_put_u16 data t )
            ( dns_put_u16 data DNS_CLASS_IN )
            ( dns_put_u32 data ttl )
            ? plain { ( dns_put_u16 data + pre tail ) } {}
            ( copy_bytes rdata at + pre tail data )
            = size + size + + pre tail 12
            = count + count 1
            ( put recs + * r REC C_TYPE -1 )
        } {}
        = r ( rec_get recs r C_NEXT )
    }
    ( vec_push [i] sets t )
    ( vec_push [i] sets ttl )
    ( vec_push [i] sets count )
    ( vec_push [i] sets ? plain start first )
    ( vec_push [i] sets ? plain - ( vec_len [u] data ) start -1 )
    ^ ? > size SET_MAX E_SET_SIZE E_NONE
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
    : ~ i n n0
    ~ < n n1 {
        : i head ( num nodes + * n NODE N_SET )
        : i first / ( vec_len [i] sets ) SET
        ? >= head 0 {
            : i bad ( _check_node names nodes recs n apex )
            ? != bad E_NONE { ( vec_push [i] w ( rec_get recs head C_LINE ) ) ^ bad } {}
            : ~ i r head
            ~ >= r 0 {
                : i t ( rec_get recs r C_TYPE )
                ? >= t 0 {
                    : i e ( _write_set nodes recs rdata r t sets data refs )
                    ? != e E_NONE { ( vec_push [i] w ( rec_get recs r C_LINE ) ) ^ e } {}
                } {}
                = r ( rec_get recs r C_NEXT )
            }
        } {}
        ( put nodes + * n NODE N_SET first )
        ( put nodes + * n NODE N_SETS - / ( vec_len [i] sets ) SET first )
        = n + n 1
    }
    ^ E_NONE
}

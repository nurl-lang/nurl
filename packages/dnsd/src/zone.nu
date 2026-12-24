// packages/dnsd/src/zone.nu — the zones a server answers from, as one
// read-only image of flat Vecs of numbers and bytes.
//
//   names   the names, each in wire form in the case the zone file gave it
//   nodes   NODE numbers a name (N_* below); a name's parent has a smaller
//           number than the name
//   table   open addressing over the nodes, at most half full: 0 for an
//           empty slot, else 31 bits of the name's hash above the node + 1
//   sets    SET numbers a record set (S_*); a node's sets are neighbours
//   data    the records in wire form
//   refs    REF numbers (R_*) a record whose data holds names a response
//           may compress (NS, CNAME, SOA, PTR, MX)
//   zones   ZONE numbers a zone (Z_*)
//   ztable  as `table`, over the zones' apex names
//
// A name that occurs only inside record data is a node too, so a response
// writes and compresses every name by its node; it lacks N_EXISTS, and a
// query for it finds nothing. An empty non-terminal (a name with no record
// and a name below it that has one) is a node that exists (RFC 4592 §2.2.2).
//
// Reads answer 0 outside a Vec: no index can stop the server.

$ `stdlib/core/vec.nu`
$ `stdlib/net/dnswire.nu`
$ `nums.nu`

: Zone {
    ( Vec u ) names
    ( Vec i ) nodes
    ( Vec i ) table
    ( Vec i ) sets
    ( Vec u ) data
    ( Vec i ) refs
    ( Vec i ) zones
    ( Vec i ) ztable
}

: i NODE 8  // numbers a node has
: i N_AT 0  // where its name starts in `names`
: i N_LEN 1  // the name's bytes, the final zero included
: i N_PARENT 2  // the name without its first label; -1 for the root
: i N_SET 3  // its first record set
: i N_SETS 4  // how many it has
: i N_CUT 5  // the zone cut at or above it, below the apex; -1 for none
: i N_WILD 6  // the node of its child `*`; -1 for none
: i N_FLAGS 7

: i N_EXISTS 1  // it has records, or a name below it has
: i N_INZONE 2  // it is at or below its zone's apex

: i SET 5
: i S_TYPE 0
: i S_TTL 1
: i S_COUNT 2
: i S_AT 3  // its records in `data`, or its first record in `refs`
: i S_LEN 4  // their bytes in `data`, or -1 for a set in `refs`

: i REF 5
: i R_AT 0  // in `data`: type, class, TTL (8 bytes), then the data but its names
: i R_PRE 1  // bytes of data before the first name
: i R_NAME 2
: i R_NAME2 3  // a second name (SOA), or -1
: i R_TAIL 4  // bytes of data after the names

: i ZONE 3
: i Z_APEX 0  // the apex's node
: i Z_SOA 1  // its SOA's record in `refs`
: i Z_NEGTTL 2  // the TTL of a negative answer (RFC 2308 §3)

// ── reads ───────────────────────────────────────────────────────

@ z_name Zone z i k → i { ^ ?? ( vec_get [u] . z names k ) { T x → # i x F → 0 } }

@ z_data Zone z i k → i { ^ ?? ( vec_get [u] . z data k ) { T x → # i x F → 0 } }

@ z_node Zone z i n i f → i { ^ ?? ( vec_get [i] . z nodes + * n NODE f ) { T x → x F → 0 } }

@ z_set Zone z i k i f → i { ^ ?? ( vec_get [i] . z sets + * k SET f ) { T x → x F → 0 } }

@ z_ref Zone z i k i f → i { ^ ?? ( vec_get [i] . z refs + * k REF f ) { T x → x F → 0 } }

@ z_zone Zone z i k i f → i { ^ ?? ( vec_get [i] . z zones + * k ZONE f ) { T x → x F → 0 } }

@ z_exists Zone z i n → b { ^ != 0 & ( z_node z n N_FLAGS ) N_EXISTS }

// The set of type `t` at node `n`, or -1.
@ z_find_set Zone z i n i t → i {
    : i first ( z_node z n N_SET )
    : i count ( z_node z n N_SETS )
    : ~ i k 0
    ~ < k count {
        ? == ( z_set z + first k S_TYPE ) t { ^ + first k } {}
        = k + k 1
    }
    ^ -1
}

// ── hashing ─────────────────────────────────────────────────────
//
// FNV-1a over the name's labels from the last to the first, each length
// byte and its letters in lower case: one pass over a name gives the hash
// of every name above it too.

: i HASH_SEED 0xCBF29CE484222325
: i HASH_MUL 0x100000001B3

@ hash_label ( Vec u ) v i at i h0 → i {
    : i n ( dns_byte v at )
    : ~ i h h0
    : ~ i k 0
    ~ <= k n {
        = h * ^^ h ( dns_fold ( dns_byte v + at k ) ) HASH_MUL
        = k + k 1
    }
    ^ h
}

// The labels of the name at `at` (checked: dns_label_name took it) into
// `w`: the offset of each, then the hash of the name from each on, both in
// the order of the name. How many.
@ hash_name ( Vec u ) v i at ( Vec i ) w → i {
    ( vec_clear [i] w )
    : ~ i k at
    : ~ i n 0
    ~ & < n 128 > ( dns_byte v k ) 0 {
        ( vec_push [i] w k )
        = k + + k 1 ( dns_byte v k )
        = n + n 1
    }
    : ~ i j 0
    ~ < j n { ( vec_push [i] w 0 ) = j + j 1 }
    : ~ i h HASH_SEED
    = j - n 1
    ~ >= j 0 {
        = h ( hash_label v ( num w j ) h )
        ( put w + n j h )
        = j - j 1
    }
    ^ n
}

// The hash of a name in zone `zi`: two zones may hold one name (a cut in
// the parent is the child's apex).
@ hash_in i h i zi → i { ^ * ^^ h zi HASH_MUL }

// Where a hash's search starts, before the table's mask, and the bits of
// it that a slot holds.
@ hash_slot i h → i { ^ ^^ h & >> h 32 0xFFFFFFFF }

@ hash_tag i h → i { ^ & >> h 32 0x7FFFFFFF }

// ── lookup ──────────────────────────────────────────────────────

// Is the name of node `n` the `len` bytes at `at`?
@ z_same Zone z i n ( Vec u ) q i at i len → b {
    ? != ( z_node z n N_LEN ) len { ^ F } {}
    : i from ( z_node z n N_AT )
    : ~ i k 0
    ~ < k len {
        ? != ( dns_fold ( z_name z + from k ) ) ( dns_fold ( dns_byte q + at k ) ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// The node of the name of `len` bytes at `at`, whose hash in its zone is
// `h`; -1 for none. The table is at most half full, so a search meets an
// empty slot after a few.
@ z_find Zone z i h ( Vec u ) q i at i len → i {
    : i mask - ( vec_len [i] . z table ) 1
    : i tag ( hash_tag h )
    : ~ i slot & ( hash_slot h ) mask
    : ~ i left mask
    ~ >= left 0 {
        : i e ?? ( vec_get [i] . z table slot ) { T x → x F → 0 }
        ? == e 0 { ^ -1 } {}
        ? == >> e 32 tag {
            : i n - & e 0xFFFFFFFF 1
            ? ( z_same z n q at len ) { ^ n } {}
        } {}
        = slot & + slot 1 mask
        = left - left 1
    }
    ^ -1
}

// The zone whose apex is the name of `len` bytes at `at`; `h` is the name's
// hash in no zone. -1 for none.
@ z_find_zone Zone z i h ( Vec u ) q i at i len → i {
    : i mask - ( vec_len [i] . z ztable ) 1
    : i tag ( hash_tag h )
    : ~ i slot & ( hash_slot h ) mask
    : ~ i left mask
    ~ >= left 0 {
        : i e ?? ( vec_get [i] . z ztable slot ) { T x → x F → 0 }
        ? == e 0 { ^ -1 } {}
        ? == >> e 32 tag {
            : i zi - & e 0xFFFFFFFF 1
            ? ( z_same z ( z_zone z zi Z_APEX ) q at len ) { ^ zi } {}
        } {}
        = slot & + slot 1 mask
        = left - left 1
    }
    ^ -1
}

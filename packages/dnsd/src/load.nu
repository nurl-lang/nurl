// packages/dnsd/src/load.nu — zone files into one image.
//
// `zone_add` reads one zone's file and adds it to the Vecs an image is made
// of; the caller keeps them, adds the next zone, and makes the Zone of them
// (zone.nu) when every file was good. An image is never changed after that:
// a reload makes a new one.

$ `stdlib/core/vec.nu`
$ `stdlib/net/dnswire.nu`
$ `nums.nu`
$ `zone.nu`
$ `build.nu`
$ `zonefile.nu`
$ `rdata.nu`

@ zone_error_text i e → s {
    ? == e E_NONE { ^ `no error` } {}
    ? == e E_SYNTAX { ^ `not a record: expected a name, a TTL, a class or a type` } {}
    ? == e E_PAREN { ^ `a parenthesis with no other half` } {}
    ? == e E_QUOTE { ^ `a quoted string that does not end` } {}
    ? == e E_ESCAPE { ^ `a backslash with nothing it can escape` } {}
    ? == e E_NAME { ^ `not a name: labels have 1 to 63 bytes, a name at most 255, and a relative one needs $ORIGIN` } {}
    ? == e E_TTL { ^ `not a TTL: a number of seconds up to 2147483647, or parts such as 1h30m` } {}
    ? == e E_NO_TTL { ^ `no TTL: give the record one, or write $TTL before it` } {}
    ? == e E_CLASS { ^ `a class other than IN` } {}
    ? == e E_TYPE { ^ `an unknown record type; any type can be written TYPE<number>` } {}
    ? == e E_TYPE_FORM { ^ `the data of this type must be written \\# <length> <hex> (RFC 3597)` } {}
    ? == e E_DIRECTIVE { ^ `an unknown directive: $ORIGIN and $TTL are the ones read` } {}
    ? == e E_INCLUDE { ^ `$INCLUDE is not read: put the records in this file` } {}
    ? == e E_NO_OWNER { ^ `an entry with no name, and none before it` } {}
    ? == e E_OUT_OF_ZONE { ^ `a name outside the zone` } {}
    ? == e E_NUMBER { ^ `not a number that fits its field` } {}
    ? == e E_ADDRESS { ^ `not an address` } {}
    ? == e E_STRING { ^ `not a string: at most 255 bytes, a backslash before any character or three digits up to 255` } {}
    ? == e E_HEX { ^ `not hexadecimal data with two digits a byte` } {}
    ? == e E_BASE64 { ^ `not base64 data` } {}
    ? == e E_RDATA { ^ `the record's data is not what its type needs` } {}
    ? == e E_RDATA_END { ^ `more data than the record's type has` } {}
    ? == e E_SIGNED { ^ `a signed zone: DNSSEC records (RRSIG, NSEC, NSEC3) are not served` } {}
    ? == e E_DNAME { ^ `DNAME is not served` } {}
    ? == e E_NO_SOA { ^ `the zone has no SOA record` } {}
    ? == e E_SOA_PLACE { ^ `a SOA record below the zone's top` } {}
    ? == e E_SOA_TWICE { ^ `a second SOA record` } {}
    ? == e E_NO_NS { ^ `the zone has no NS record at its top` } {}
    ? == e E_CNAME_OTHER { ^ `a name with a CNAME record can have no other record (RFC 2181 10.1)` } {}
    ? == e E_CNAME_TWICE { ^ `a name with two CNAME records` } {}
    ? == e E_WILD_NS { ^ `NS records at a wildcard have no meaning (RFC 4592 4.2)` } {}
    ? == e E_SET_SIZE { ^ `a record set larger than a response can be` } {}
    ? == e E_ZONE_TWICE { ^ `the zone is loaded already` } {}
    ^ `a control character`
}

// A name in text form (a command line's, a configuration's) in wire form
// into `nm`; it is absolute with or without its last dot.
@ name_from_text ( Vec u ) t ( Vec u ) nm → b {
    : ( Vec u ) root ( vec_new [u] )
    ( vec_push [u] root 0 )
    : ~ ( Vec i ) l ( lex_new )
    ? != ( lex_next t l ) K_WORD { ^ F } {}
    ? != ( num l L_END ) ( vec_len [u] t ) { ^ F } {}
    ^ ( name_of t l root nm )
}

// ── an entry ────────────────────────────────────────────────────

// The type the word read last names, into L_TYPE. E_NONE, or why it can have
// no record here.
@ _take_type ( Vec u ) t ( Vec i ) l → i {
    ? | | ( word_is t l `CH` ) ( word_is t l `HS` ) ( word_is t l `CS` ) { ^ E_CLASS } {}
    : i ty ( type_of t l )
    ? | | < ty 1 == ty DNS_TYPE_OPT & >= ty 128 <= ty 255 { ^ E_TYPE } {}
    ? | | | == ty 46 == ty 47 == ty 50 == ty 51 { ^ E_SIGNED } {}
    ? == ty 39 { ^ E_DNAME } {}
    ( put l L_TYPE ty )
    ^ E_NONE
}

// The words between an owner and its data: a TTL and a class, each once and
// in any order, then the type. The first is read. E_NONE, or why not.
@ _read_type ( Vec u ) t ( Vec i ) l → i {
    ( put l L_TTL -1 )
    : ~ b class F
    : ~ i left 3
    ~ > left 0 {
        ? != ( num l L_KIND ) K_WORD { ^ E_SYNTAX } {}
        ? & < ( num l L_TTL ) 0 >= ( _digit ( dns_byte t ( num l L_AT ) ) ) 0 {
            : i s ( ttl_of t l )
            ? < s 0 { ^ E_TTL } {}
            ( put l L_TTL s )
            ( put l L_LAST s )
        } {
            ? | class ! ( word_is t l `IN` ) { ^ ( _take_type t l ) } {}
            = class T
        }
        : i _k ( lex_next t l )
        = left - left 1
    }
    ^ E_SYNTAX
}

// The entry's TTL: its own, or $TTL, or the one given last (RFC 1035 §5.1,
// RFC 2308 §4); -1 for none.
@ _entry_ttl ( Vec i ) l → i {
    ? >= ( num l L_TTL ) 0 { ^ ( num l L_TTL ) } {}
    ? >= ( num l L_DFLT ) 0 { ^ ( num l L_DFLT ) } {}
    ^ ( num l L_LAST )
}

// `$ORIGIN` and `$TTL`, the directive's word read.
@ _directive ( Vec u ) t ( Vec i ) l ( Vec u ) origin ( Vec u ) nm → i {
    ? ( word_is t l `$INCLUDE` ) { ^ E_INCLUDE } {}
    : b org ( word_is t l `$ORIGIN` )
    ? ! | org ( word_is t l `$TTL` ) { ^ E_DIRECTIVE } {}
    ? != ( lex_next t l ) K_WORD { ^ E_SYNTAX } {}
    ? org {
        ? ! ( name_of t l origin nm ) { ^ E_NAME } {}
        ( vec_clear [u] origin )
        ( append_bytes origin nm )
    } {
        : i s ( ttl_of t l )
        ? < s 0 { ^ E_TTL } {}
        ( put l L_DFLT s )
    }
    ^ ? ( _is_end ( lex_next t l ) ) E_NONE E_SYNTAX
}

@ _is_generic ( Vec u ) t ( Vec i ) l → b { ^ & == ( num l L_KIND ) K_WORD ( word_is t l `\\#` ) }

// What stopped the entry, and L_LINE its line: the reader's own error, if it
// has one, tells more than `e`, which is about the word read last.
@ _why ( Vec i ) l i e → i {
    ? != ( num l L_ERR ) E_NONE { ^ ( num l L_ERR ) } {}
    ( put l L_LINE ( num l L_WLINE ) )
    ^ e
}

// The entry's owner, its word read, into L_OWNER.
@ _read_owner ( Vec u ) t ( Vec i ) l ( Vec u ) names ( Vec i ) nodes ( Vec i ) table ( Vec i ) hashes i zi ( Vec u ) origin ( Vec u ) nm ( Vec i ) w → i {
    ? | != ( num l L_KIND ) K_WORD ! ( name_of t l origin nm ) { ^ E_NAME } {}
    : i n ( intern names nodes table hashes nm zi w )
    ( put l L_OWNER n )
    ^ ? == 0 & ( num nodes + * n NODE N_FLAGS ) N_INZONE E_OUT_OF_ZONE E_NONE
}

// The record's data in either form, its first word read.
@ _read_data ( Vec u ) t ( Vec i ) l i type ( Vec u ) names ( Vec i ) nodes ( Vec i ) table ( Vec i ) hashes i zi ( Vec u ) origin ( Vec u ) nm ( Vec u ) gen ( Vec i ) w ( Vec u ) rdata → i {
    ( vec_clear [u] gen )
    ? ( _is_generic t l ) { ^ ( rdata_generic t l type names nodes table hashes zi gen nm w rdata ) } {}
    ^ ( rdata_text t l type names nodes table hashes zi origin gen nm w rdata )
}

// The record after the entry's owner, whose first word is read.
@ _read_record ( Vec u ) t ( Vec i ) l ( Vec u ) names ( Vec i ) nodes ( Vec i ) table ( Vec i ) hashes i zi i apex ( Vec u ) origin ( Vec i ) recs ( Vec u ) rdata ( Vec i ) dups ( Vec i ) dhashes ( Vec u ) nm ( Vec u ) gen ( Vec i ) w → i {
    : i line ( num l L_LINE )
    : i owner ( num l L_OWNER )
    : i te ( _read_type t l )
    ? != te E_NONE { ^ te } {}
    : i type ( num l L_TYPE )
    : i ttl ( _entry_ttl l )
    ? < ttl 0 { ^ E_NO_TTL } {}
    ? & == type DNS_TYPE_SOA != owner apex { ^ E_SOA_PLACE } {}
    : i at ( vec_len [u] rdata )
    ( put l L_PRE -1 )
    ( put l L_NAME -1 )
    ( put l L_NAME2 -1 )
    : i _k ( lex_next t l )
    : i de ( _read_data t l type names nodes table hashes zi origin nm gen w rdata )
    ? != de E_NONE { ^ de } {}
    : i pre ? < ( num l L_NAME ) 0 - ( vec_len [u] rdata ) at ( num l L_PRE )
    ( rec_add nodes recs rdata dups dhashes owner type ttl at pre ( num l L_NAME ) ( num l L_NAME2 ) line ( plain_from rdata at type ) )
    ^ E_NONE
}

// Every record of a zone file. E_NONE, or why it stops; `l` has the line.
@ _read_records ( Vec u ) t ( Vec i ) l ( Vec u ) names ( Vec i ) nodes ( Vec i ) table ( Vec i ) hashes i zi i apex ( Vec u ) origin ( Vec i ) recs ( Vec u ) rdata → i {
    : ( Vec i ) dups ( vec_new [i] )
    : ( Vec i ) dhashes ( vec_new [i] )
    : ( Vec u ) nm ( vec_new [u] )
    : ( Vec u ) gen ( vec_new [u] )
    : ( Vec i ) w ( vec_new [i] )
    : ~ i kind ( lex_next t l )
    ~ & != kind K_END != kind K_ERR {
        // one entry can name three names of up to 128 labels
        ( table_room table hashes 400 )
        ( table_room dups dhashes 2 )
        : b blank == kind K_BLANK
        : b order & == kind K_WORD == ( dns_byte t ( num l L_AT ) ) 36
        : b named & & ! blank ! order != kind K_LINE
        : ~ i e E_NONE
        ? order { = e ( _directive t l origin nm ) } {}
        ? named { = e ( _read_owner t l names nodes table hashes zi origin nm w ) } {}
        ? != e E_NONE { ^ ( _why l e ) } {}
        ? | named blank {
            ? ! ( _is_end ( lex_next t l ) ) {
                = e ? < ( num l L_OWNER ) 0 E_NO_OWNER
                ( _read_record t l names nodes table hashes zi apex origin recs rdata dups dhashes nm gen w )
            } { = e ? named E_SYNTAX E_NONE }
        } {}
        ? != e E_NONE { ^ ( _why l e ) } {}
        = kind ? == ( num l L_KIND ) K_END K_END ( lex_next t l )
    }
    ^ ( num l L_ERR )
}

// ── a zone ──────────────────────────────────────────────────────

// Read the zone `zname` (a name in wire form) from the text of its file.
// E_NONE, or why it is refused, and `l` says at which line (0: none in
// particular); the image's Vecs are then of no use.
@ zone_add ( Vec u ) names ( Vec i ) nodes ( Vec i ) table ( Vec i ) hashes ( Vec i ) sets ( Vec u ) data ( Vec i ) refs ( Vec i ) zones ( Vec i ) ztable ( Vec i ) zhashes ( Vec u ) t ( Vec u ) zname ( Vec i ) l → i {
    : ( Vec i ) w ( vec_new [i] )
    : i zi ( vec_len [i] zhashes )
    : i nl ( hash_name zname 0 w )
    : i zh ? > nl 0 ( num w nl ) HASH_SEED
    ( table_room ztable zhashes 1 )
    : i n0 ( vec_len [i] hashes )
    // the apex and what is above it, which is not in the zone
    ( table_room table hashes 400 )
    : i apex ( intern names nodes table hashes zname zi w )
    ( put nodes + * apex NODE N_FLAGS N_INZONE )
    ? ( _zone_known names nodes zones zhashes zh zname ) { ( put l L_LINE 0 ) ^ E_ZONE_TWICE } {}
    : ( Vec u ) origin ( vec_new [u] )
    ( append_bytes origin zname )
    : ( Vec i ) recs ( vec_new [i] )
    : ( Vec u ) rdata ( vec_new [u] )
    : i re ( _read_records t l names nodes table hashes zi apex origin recs rdata )
    ? != re E_NONE { ^ re } {}
    : i ce ( zone_compile names nodes recs rdata n0 apex sets data refs w )
    ? != ce E_NONE { ( put l L_LINE ( num w 0 ) ) ^ ce } {}
    // the SOA, and the TTL of a negative answer: the lesser of its own and
    // its last field (RFC 2308 §3)
    : ~ i s ( num nodes + * apex NODE N_SET )
    ~ & < s / ( vec_len [i] sets ) SET != ( num sets + * s SET S_TYPE ) DNS_TYPE_SOA { = s + s 1 }
    : i ref ( num sets + * s SET S_AT )
    : i ttl ( num sets + * s SET S_TTL )
    : i min ( dns_u32 data + ( num refs + * ref REF R_AT ) 24 )
    ( vec_push [i] zones apex )
    ( vec_push [i] zones ref )
    ( vec_push [i] zones ? < min ttl min ttl )
    ( vec_push [i] zhashes zh )
    ( _table_put ztable zh zi )
    ^ E_NONE
}

// Is there a zone of this name already?
@ _zone_known ( Vec u ) names ( Vec i ) nodes ( Vec i ) zones ( Vec i ) zhashes i zh ( Vec u ) zname → b {
    : i n ( vec_len [i] zhashes )
    : ~ i k 0
    ~ < k n {
        ? == ( num zhashes k ) zh {
            : i a ( num zones + * k ZONE Z_APEX )
            : i len ( num nodes + * a NODE N_LEN )
            ? & == len ( vec_len [u] zname ) ( _same_name names ( num nodes + * a NODE N_AT ) zname 0 len ) { ^ T } {}
        } {}
        = k + k 1
    }
    ^ F
}

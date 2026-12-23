// packages/dnsd/src/rdata.nu — the data of a record, from its presentation
// form or from RFC 3597's `\# <length> <hex>`.
//
// `rdata_form` says of each type what its data is made of, field by field;
// both readers follow it. A name a response may compress (RFC 3597 §4: only
// in the types of RFC 1035) becomes a node; everything else is bytes in
// `rdata`, those before the names and those after them.

$ `stdlib/core/vec.nu`
$ `stdlib/net/dnswire.nu`
$ `nums.nu`
$ `zone.nu`
$ `build.nu`
$ `zonefile.nu`

: i D_NONE -1  // a type with no presentation form here
: i D_END 0
: i D_NAME 1  // a name a response may compress
: i D_PLAIN 2  // a name it may not
: i D_U8 3
: i D_U16 4
: i D_U32 5
: i D_TTL 6  // a number of seconds, units allowed
: i D_A 7
: i D_AAAA 8
: i D_STRING 9  // one character string (RFC 1035 §3.3)
: i D_STRINGS 10  // one or more, to the end
: i D_HEX 11  // to the end
: i D_BASE64 12  // to the end
: i D_TAG 13  // CAA's property tag (RFC 8659 §4.1)
: i D_TEXT 14  // bytes with no length before them, to the end; maybe none
: i D_URI 15  // the same, at least one (RFC 7553 §4.4)

// ── types ───────────────────────────────────────────────────────

// The type the word read last names, or -1.
@ type_of ( Vec u ) t ( Vec i ) l → i {
    ? ( word_is t l `A` ) { ^ DNS_TYPE_A } {}
    ? ( word_is t l `AAAA` ) { ^ DNS_TYPE_AAAA } {}
    ? ( word_is t l `NS` ) { ^ DNS_TYPE_NS } {}
    ? ( word_is t l `CNAME` ) { ^ DNS_TYPE_CNAME } {}
    ? ( word_is t l `MX` ) { ^ DNS_TYPE_MX } {}
    ? ( word_is t l `TXT` ) { ^ DNS_TYPE_TXT } {}
    ? ( word_is t l `PTR` ) { ^ DNS_TYPE_PTR } {}
    ? ( word_is t l `SRV` ) { ^ DNS_TYPE_SRV } {}
    ? ( word_is t l `CAA` ) { ^ DNS_TYPE_CAA } {}
    ? ( word_is t l `SOA` ) { ^ DNS_TYPE_SOA } {}
    ? ( word_is t l `DS` ) { ^ DNS_TYPE_DS } {}
    ? ( word_is t l `HINFO` ) { ^ 13 } {}
    ? ( word_is t l `RP` ) { ^ 17 } {}
    ? ( word_is t l `AFSDB` ) { ^ 18 } {}
    ? ( word_is t l `NAPTR` ) { ^ 35 } {}
    ? ( word_is t l `KX` ) { ^ 36 } {}
    ? ( word_is t l `DNAME` ) { ^ 39 } {}
    ? ( word_is t l `SSHFP` ) { ^ 44 } {}
    ? ( word_is t l `RRSIG` ) { ^ 46 } {}
    ? ( word_is t l `NSEC` ) { ^ 47 } {}
    ? ( word_is t l `DNSKEY` ) { ^ 48 } {}
    ? ( word_is t l `NSEC3` ) { ^ 50 } {}
    ? ( word_is t l `NSEC3PARAM` ) { ^ 51 } {}
    ? ( word_is t l `TLSA` ) { ^ 52 } {}
    ? ( word_is t l `SMIMEA` ) { ^ 53 } {}
    ? ( word_is t l `CDS` ) { ^ 59 } {}
    ? ( word_is t l `CDNSKEY` ) { ^ 60 } {}
    ? ( word_is t l `OPENPGPKEY` ) { ^ 61 } {}
    ? ( word_is t l `SVCB` ) { ^ 64 } {}
    ? ( word_is t l `HTTPS` ) { ^ 65 } {}
    ? ( word_is t l `SPF` ) { ^ 99 } {}
    ? ( word_is t l `URI` ) { ^ 256 } {}
    // TYPE<n> (RFC 3597 §5)
    : i at ( num l L_AT )
    ? | | | <= - ( num l L_END ) at 4 != ( dns_fold ( dns_byte t at ) ) 116 != ( dns_fold ( dns_byte t + at 1 ) ) 121
    | != ( dns_fold ( dns_byte t + at 2 ) ) 112 != ( dns_fold ( dns_byte t + at 3 ) ) 101 { ^ -1 } {}
    ^ ( number t + at 4 ( num l L_END ) 65535 )
}

// What field `k` of a type's data is.
@ rdata_form i type i k → i {
    ? | == type DNS_TYPE_NS | == type DNS_TYPE_CNAME == type DNS_TYPE_PTR { ^ ? == k 0 D_NAME D_END } {}
    ? == type DNS_TYPE_A { ^ ? == k 0 D_A D_END } {}
    ? == type DNS_TYPE_AAAA { ^ ? == k 0 D_AAAA D_END } {}
    ? | == type DNS_TYPE_TXT == type 99 { ^ ? == k 0 D_STRINGS D_END } {}
    ? == type DNS_TYPE_MX { ^ ? == k 0 D_U16 ? == k 1 D_NAME D_END } {}
    ? == type DNS_TYPE_SOA { ^ ? <= k 1 D_NAME ? == k 2 D_U32 ? <= k 6 D_TTL D_END } {}
    ? == type DNS_TYPE_SRV { ^ ? <= k 2 D_U16 ? == k 3 D_PLAIN D_END } {}
    ? == type DNS_TYPE_CAA { ^ ? == k 0 D_U8 ? == k 1 D_TAG ? == k 2 D_TEXT D_END } {}
    ? | == type DNS_TYPE_DS == type 59 { ^ ? == k 0 D_U16 ? <= k 2 D_U8 ? == k 3 D_HEX D_END } {}
    ? | == type 52 == type 53 { ^ ? <= k 2 D_U8 ? == k 3 D_HEX D_END } {}
    ? == type 44 { ^ ? <= k 1 D_U8 ? == k 2 D_HEX D_END } {}
    ? == type 13 { ^ ? <= k 1 D_STRING D_END } {}
    ? == type 17 { ^ ? <= k 1 D_PLAIN D_END } {}
    ? | == type 18 == type 36 { ^ ? == k 0 D_U16 ? == k 1 D_PLAIN D_END } {}
    ? == type 35 { ^ ? <= k 1 D_U16 ? <= k 4 D_STRING ? == k 5 D_PLAIN D_END } {}
    ? | == type 48 == type 60 { ^ ? == k 0 D_U16 ? <= k 2 D_U8 ? == k 3 D_BASE64 D_END } {}
    ? == type 61 { ^ ? == k 0 D_BASE64 D_END } {}
    ? == type 256 { ^ ? <= k 1 D_U16 ? == k 2 D_URI D_END } {}
    ^ D_NONE
}

// ── addresses ───────────────────────────────────────────────────

// An IPv4 address in the bytes from `at` to `end`, or -1. A part has no
// zero before it: some would read such a part as octal.
@ ipv4 ( Vec u ) t i at i end → i {
    : ~ i sum 0
    : ~ i part 0
    : ~ i digits 0
    : ~ i dots 0
    : ~ i k at
    ~ < k end {
        : i c ( dns_byte t k )
        : i d ( _digit c )
        ? >= d 0 {
            ? & > digits 0 == part 0 { ^ -1 } {}
            = part + * part 10 d
            = digits + digits 1
            ? > part 255 { ^ -1 } {}
        } {
            ? | | != c 46 == digits 0 == dots 3 { ^ -1 } {}
            = sum | << sum 8 part
            = part 0
            = digits 0
            = dots + dots 1
        }
        = k + k 1
    }
    ? | != dots 3 == digits 0 { ^ -1 } {}
    ^ | << sum 8 part
}

@ _nibble i c0 → i {
    : i c ( dns_fold c0 )
    ? & >= c 97 <= c 102 { ^ - c 87 } {}
    ^ ( _digit c )
}

// The 16 bytes of an IPv6 address (RFC 4291 §2.2) at the end of `out`. Its
// groups go through `w`.
@ ipv6 ( Vec u ) t i at i end ( Vec i ) w ( Vec u ) out → b {
    ( vec_clear [i] w )
    : ~ i gap -1  // the group `::` stands before
    : ~ i k at
    ? == ( dns_byte t at ) 58 {
        ? | != ( dns_byte t + at 1 ) 58 < end + at 2 { ^ F } {}
        = gap 0
        = k + at 2
    } {}
    ~ < k end {
        : i start k
        : ~ i g 0
        ~ & < k end >= ( _nibble ( dns_byte t k ) ) 0 {
            = g | << & g 0xFFFFF 4 ( _nibble ( dns_byte t k ) )
            = k + k 1
        }
        ? & < k end == ( dns_byte t k ) 46 {
            : i v ( ipv4 t start end )
            ? < v 0 { ^ F } {}
            ( vec_push [i] w >> v 16 )
            ( vec_push [i] w & v 65535 )
            = k end
        } {
            ? | == k start > - k start 4 { ^ F } {}
            ( vec_push [i] w g )
            ? < k end {
                ? | != ( dns_byte t k ) 58 >= + k 1 end { ^ F } {}
                = k + k 1
                ? == ( dns_byte t k ) 58 {
                    ? >= gap 0 { ^ F } {}
                    = gap ( vec_len [i] w )
                    = k + k 1
                } {}
            } {}
        }
        ? > ( vec_len [i] w ) 8 { ^ F } {}
    }
    : i n ( vec_len [i] w )
    ? ? < gap 0 != n 8 > n 7 { ^ F } {}
    : ~ i j 0
    ~ < j 8 {
        : i skip - 8 n
        : i g ? | < gap 0 < j gap ( num w j ) ? < j + gap skip 0 ( num w - j skip )
        ( dns_put_u16 out g )
        = j + j 1
    }
    ^ T
}

// ── one field ───────────────────────────────────────────────────

@ _is_end i kind → b { ^ | == kind K_LINE == kind K_END }

// A string with its length byte before it, from the word read last.
@ _put_string ( Vec u ) t ( Vec i ) l ( Vec u ) out → i {
    : i at ( vec_len [u] out )
    ( vec_push [u] out 0 )
    : i n ( bytes_of t l out )
    ? | < n 0 > n 255 { ^ E_STRING } {}
    : b _n ( vec_set [u] out at # u n )
    ^ E_NONE
}

// Is `c` a letter or a digit (RFC 8659 §4.1: what a CAA tag is made of)?
@ _tag_byte i c → b {
    : i f ( dns_fold c )
    ^ | >= ( _digit c ) 0 & >= f 97 <= f 122
}

// CAA's tag: 1 to 255 letters and digits after their count.
@ _put_tag ( Vec u ) t ( Vec i ) l ( Vec u ) out → i {
    : i n - ( num l L_END ) ( num l L_AT )
    ? | < n 1 > n 255 { ^ E_STRING } {}
    ( vec_push [u] out # u n )
    : ~ i k 0
    ~ < k n {
        : i c ( dns_byte t + ( num l L_AT ) k )
        ? ! ( _tag_byte c ) { ^ E_STRING } {}
        ( vec_push [u] out # u c )
        = k + k 1
    }
    ^ E_NONE
}

// Hex digits, an even count in each word, from the word read last to the
// end of the entry.
@ _put_hex ( Vec u ) t ( Vec i ) l ( Vec u ) out → i {
    : ~ i kind ( num l L_KIND )
    ~ ! ( _is_end kind ) {
        ? != kind K_WORD { ^ E_HEX } {}
        : ~ i k ( num l L_AT )
        : i end ( num l L_END )
        ? != 0 & - end k 1 { ^ E_HEX } {}
        ~ < k end {
            : i hi ( _nibble ( dns_byte t k ) )
            : i lo ( _nibble ( dns_byte t + k 1 ) )
            ? | < hi 0 < lo 0 { ^ E_HEX } {}
            ( vec_push [u] out # u | << hi 4 lo )
            = k + k 2
        }
        = kind ( lex_next t l )
    }
    ^ E_NONE
}

@ _base64 i c → i {
    ? & >= c 65 <= c 90 { ^ - c 65 } {}
    ? & >= c 97 <= c 122 { ^ - c 71 } {}
    ? & >= c 48 <= c 57 { ^ + c 4 } {}
    ? == c 43 { ^ 62 } {}
    ? == c 47 { ^ 63 } {}
    ^ -1
}

// Base64 (RFC 4648 §4) from the word read last to the end of the entry.
@ _put_base64 ( Vec u ) t ( Vec i ) l ( Vec u ) out → i {
    : ~ i kind ( num l L_KIND )
    : ~ i bits 0
    : ~ i have 0  // digits of the group being read
    : ~ i pad 0
    ~ ! ( _is_end kind ) {
        ? != kind K_WORD { ^ E_BASE64 } {}
        : ~ i k ( num l L_AT )
        : i end ( num l L_END )
        ~ < k end {
            : i c ( dns_byte t k )
            ? == c 61 {
                = pad + pad 1
                ? | < + have pad 3 > + have pad 4 { ^ E_BASE64 } {}
            } {
                : i d ( _base64 c )
                ? | < d 0 > pad 0 { ^ E_BASE64 } {}
                = bits | << & bits 0x3FFFF 6 d
                = have + have 1
                ? == have 4 {
                    ( vec_push [u] out # u & >> bits 16 255 )
                    ( vec_push [u] out # u & >> bits 8 255 )
                    ( vec_push [u] out # u & bits 255 )
                    = have 0
                } {}
            }
            = k + k 1
        }
        = kind ( lex_next t l )
    }
    ? & == have 0 == pad 0 { ^ E_NONE } {}
    ? != + have pad 4 { ^ E_BASE64 } {}
    ? == have 3 {
        ( vec_push [u] out # u & >> bits 10 255 )
        ( vec_push [u] out # u & >> bits 2 255 )
    } {
        ( vec_push [u] out # u & >> bits 4 255 )
    }
    ^ E_NONE
}

// A number field from the word read last.
@ _put_number ( Vec u ) t ( Vec i ) l i form ( Vec u ) out → i {
    ? == form D_TTL {
        : i s ( ttl_of t l )
        : i v ? == s -2 ( number t ( num l L_AT ) ( num l L_END ) 0xFFFFFFFF ) s
        ? < v 0 { ^ E_NUMBER } {}
        ( dns_put_u32 out v )
        ^ E_NONE
    } {}
    : i max ? == form D_U8 255 ? == form D_U16 65535 0xFFFFFFFF
    : i v ( number t ( num l L_AT ) ( num l L_END ) max )
    ? < v 0 { ^ E_NUMBER } {}
    ? == form D_U8 { ( vec_push [u] out # u v ) ^ E_NONE } {}
    ? == form D_U16 { ( dns_put_u16 out v ) ^ E_NONE } {}
    ( dns_put_u32 out v )
    ^ E_NONE
}

// A field of bytes: every form but the names, from the word read last. A
// form that goes to the end of the entry has read that end.
@ _put_field ( Vec u ) t ( Vec i ) l i form ( Vec i ) w ( Vec u ) out → i {
    : i kind ( num l L_KIND )
    ? == form D_STRING { ^ ( _put_string t l out ) } {}
    ? == form D_STRINGS {
        : ~ i k kind
        ~ ! ( _is_end k ) {
            ? == k K_ERR { ^ E_SYNTAX } {}
            : i e ( _put_string t l out )
            ? != e E_NONE { ^ e } {}
            = k ( lex_next t l )
        }
        ^ E_NONE
    } {}
    ? == form D_TEXT { ^ ? < ( bytes_of t l out ) 0 E_STRING E_NONE } {}
    ? == form D_URI { ^ ? < ( bytes_of t l out ) 1 E_STRING E_NONE } {}
    ? != kind K_WORD { ^ E_RDATA } {}
    ? == form D_A {
        : i a ( ipv4 t ( num l L_AT ) ( num l L_END ) )
        ? < a 0 { ^ E_ADDRESS } {}
        ( dns_put_u32 out a )
        ^ E_NONE
    } {}
    ? == form D_AAAA { ^ ? ( ipv6 t ( num l L_AT ) ( num l L_END ) w out ) E_NONE E_ADDRESS } {}
    ? == form D_HEX { ^ ( _put_hex t l out ) } {}
    ? == form D_BASE64 { ^ ( _put_base64 t l out ) } {}
    ? == form D_TAG { ^ ( _put_tag t l out ) } {}
    ^ ( _put_number t l form out )
}

// ── the data of a record ────────────────────────────────────────

@ _to_end i form → b { ^ | | == form D_STRINGS == form D_HEX == form D_BASE64 }

@ _note_name ( Vec i ) l i node i pre → v {
    ? < ( num l L_NAME ) 0 {
        ( put l L_NAME node )
        ( put l L_PRE pre )
    } { ( put l L_NAME2 node ) }
}

// The data of a record of type `type` whose first word is read, to the end
// of its entry. E_NONE, or why not. (`gen` is scratch, as rdata_generic's.)
@ rdata_text ( Vec u ) t ( Vec i ) l i type ( Vec u ) names ( Vec i ) nodes ( Vec i ) table ( Vec i ) hashes i zi ( Vec u ) origin ( Vec u ) gen ( Vec u ) nm ( Vec i ) w ( Vec u ) rdata → i {
    ( vec_clear [u] gen )
    : i start ( vec_len [u] rdata )
    : ~ i k 0
    : ~ i kind ( num l L_KIND )
    ~ < k 8 {
        : i form ( rdata_form type k )
        ? == form D_NONE { ^ E_TYPE_FORM } {}
        ? == form D_END { ^ ? ( _is_end kind ) E_NONE E_RDATA_END } {}
        ? | ( _is_end kind ) == kind K_ERR { ^ E_RDATA } {}
        ? | == form D_NAME == form D_PLAIN {
            ? | != kind K_WORD ! ( name_of t l origin nm ) { ^ E_NAME } {}
            ? == form D_PLAIN { ( append_bytes rdata nm ) } {
                ( _note_name l ( intern names nodes table hashes nm zi w ) - ( vec_len [u] rdata ) start )
            }
        } {
            : i e ( _put_field t l form w rdata )
            ? != e E_NONE { ^ e } {}
        }
        = kind ? ( _to_end form ) ( num l L_KIND ) ( lex_next t l )
        = k + k 1
    }
    ^ E_RDATA_END
}

@ _tag_ok ( Vec u ) gen i at i n → b {
    : ~ i k 0
    ~ & < k n ( _tag_byte ( dns_byte gen + at k ) ) { = k + k 1 }
    ^ & > n 0 == k n
}

// How many of the bytes of `gen` from `at` on field `form` takes; -1 when
// they are not one.
@ _wire_len ( Vec u ) gen i at i form → i {
    : i left - ( vec_len [u] gen ) at
    ? == form D_U8 { ^ ? >= left 1 1 -1 } {}
    ? == form D_U16 { ^ ? >= left 2 2 -1 } {}
    ? | | == form D_U32 == form D_TTL == form D_A { ^ ? >= left 4 4 -1 } {}
    ? == form D_AAAA { ^ ? >= left 16 16 -1 } {}
    ? | == form D_STRING == form D_TAG {
        : i n ( dns_byte gen at )
        ? | < n 0 > + n 1 left { ^ -1 } {}
        ? & == form D_TAG ! ( _tag_ok gen + at 1 n ) { ^ -1 } {}
        ^ + n 1
    } {}
    ? == form D_STRINGS {
        : ~ i k at
        ~ < k ( vec_len [u] gen ) { = k + + k 1 ( dns_byte gen k ) }
        ^ ? & > left 0 == k ( vec_len [u] gen ) left -1
    } {}
    ? | == form D_NAME == form D_PLAIN {
        : i e ( dns_label_name gen at ( vec_len [u] gen ) )
        ^ ? < e 0 -1 - e at
    } {}
    // to the end: hex, base64 or text, of which only CAA's may be nothing
    ^ ? | > left 0 == form D_TEXT left -1
}

// How many bytes of a record's data, the last in `rdata` and starting at
// `at`, come before the names a response may not compress; all of them when
// it has none. (Every type that has such names ends with them.)
@ plain_from ( Vec u ) rdata i at i type → i {
    : i n - ( vec_len [u] rdata ) at
    : ~ i off 0
    : ~ i k 0
    ~ < k 8 {
        : i form ( rdata_form type k )
        ? == form D_PLAIN { ^ off } {}
        ? | | == form D_NONE == form D_END == form D_NAME { ^ n } {}
        : i took ( _wire_len rdata + at off form )
        ? < took 0 { ^ n } {}
        = off + off took
        = k + k 1
    }
    ^ n
}

// The data as `\# <length> <hex>`, its `\#` read. `gen` holds it on the
// way; a type whose form is known must have it, and its names become nodes.
@ rdata_generic ( Vec u ) t ( Vec i ) l i type ( Vec u ) names ( Vec i ) nodes ( Vec i ) table ( Vec i ) hashes i zi ( Vec u ) gen ( Vec u ) nm ( Vec i ) w ( Vec u ) rdata → i {
    ? != ( lex_next t l ) K_WORD { ^ E_NUMBER } {}
    : i want ( number t ( num l L_AT ) ( num l L_END ) 65535 )
    ? < want 0 { ^ E_NUMBER } {}
    ( vec_clear [u] gen )
    : i _k ( lex_next t l )
    : i e ( _put_hex t l gen )
    ? != e E_NONE { ^ e } {}
    ? != want ( vec_len [u] gen ) { ^ E_RDATA } {}
    ? == ( rdata_form type 0 ) D_NONE { ( append_bytes rdata gen ) ^ E_NONE } {}
    : i start ( vec_len [u] rdata )
    : ~ i at 0
    : ~ i k 0
    ~ < k 8 {
        : i form ( rdata_form type k )
        ? == form D_END { ^ ? == at want E_NONE E_RDATA } {}
        : i n ( _wire_len gen at form )
        ? < n 0 { ^ E_RDATA } {}
        ? == form D_NAME {
            ( vec_clear [u] nm )
            ( copy_bytes gen at n nm )
            ( _note_name l ( intern names nodes table hashes nm zi w ) - ( vec_len [u] rdata ) start )
        } { ( copy_bytes gen at n rdata ) }
        = at + at n
        = k + k 1
    }
    ^ E_RDATA
}

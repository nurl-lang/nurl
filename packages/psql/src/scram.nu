// packages/psql/src/scram.nu — the client's side of SCRAM-SHA-256 (RFC 5802,
// RFC 7677), over plaintext or bound to the TLS connection (RFC 5929).
//
//   : PgScram x \ ( pg_scram_choose offered bound must )   the mechanism, of those the server offers
//   ( pg_scram_first x nonce )                  → String     what goes with it
//   ( pg_scram_final x password nonce server )  → ?PgProof   the proof, and the one to expect back

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/encode.nu`
$ `stdlib/std/hash_sha256.nu`
$ `stdlib/std/hash_sha512.nu`
$ `stdlib/std/pbkdf2.nu`
$ `stdlib/std/x509.nu`

// More rounds than this are not computed: the number is the server's, before
// it has proved anything. (PostgreSQL's default is 4096.)
: i PG_SCRAM_ROUNDS 10000000

: PgScram {
    s mechanism
    s header  // which channel binding: p=…, y (the server offers none) or n (none here)
    ( Vec u ) bound  // the hash of the server's certificate, for p=
}

: PgProof {
    String message  // the client's last
    String expected  // what the server's last has to be
}

// The hash of a certificate that both ends of a TLS connection know: by the
// hash its signature is made with. Empty for a signature that names none.
@ pg_scram_bound ( Vec u ) der → ( Vec u ) {
    : X509 cert ( x509_parse der )
    ? ! . cert ok { ^ ( vec_new [u] ) } {}
    : i alg . cert sig_alg
    ? | == alg 1 == alg 4 { ^ ( sha256_pure der ) } {}
    ? | == alg 2 == alg 5 { ^ ( sha384_pure der ) } {}
    ? == alg 3 { ^ ( sha512_pure der ) } {}
    ^ ( vec_new [u] )
}

// `offered` is the server's list: names, each with a zero byte after it, and
// an empty one. `bound` is empty when the connection cannot be bound; with
// `must` nothing but a bound login will do.
//
// A client that could bind but finds no offer says so (`y`): a server that
// did offer it then knows that somebody took the offer out.
@ pg_scram_choose ( Slice u ) offered ( Vec u ) bound b must → ?PgScram {
    : b can > ( vec_len [u] bound ) 0
    ? & can ( __sc_offers offered `SCRAM-SHA-256-PLUS` ) { ^ @ ?PgScram { T @ PgScram { `SCRAM-SHA-256-PLUS` `p=tls-server-end-point,,` ( vec_clone [u] bound ) } } } {}
    ? | must ! ( __sc_offers offered `SCRAM-SHA-256` ) { ^ @ ?PgScram { F } } {}
    ^ @ ?PgScram { T @ PgScram { `SCRAM-SHA-256` ? can `y,,` `n,,` ( vec_new [u] ) } }
}

@ __sc_offers ( Slice u ) offered s name → b {
    : i n ( slice_len [u] offered )
    : ( Slice u ) want ( slice_of_str name )
    : ~ i from 0
    ~ < from n {
        : ~ i end from
        ~ & < end n != ( slice_byte offered end ) 0 { = end + end 1 }
        ? | == end n == end from { ^ F } {}
        ? ( slice_bytes_eq ( slice_window [u] offered from - end from ) want ) { ^ T } {}
        = from + end 1
    }
    ^ F
}

// (The server knows the user from the startup message; the name here stays
// empty.)
@ __sc_bare s nonce → String {
    : String out ( string_from `n=,r=` )
    ( string_push_str out nonce )
    ^ out
}

@ pg_scram_first PgScram x s nonce → String {
    : String out ( string_from . x header )
    ( string_append out ( __sc_bare nonce ) )
    ^ out
}

@ __sc_bytes String text → ( Vec u ) { ^ ( bytes_from_str ( string_data text ) ) }

// What follows `name` in the attribute; F when it is another one.
@ __sc_value String part s name → ?String {
    ? ! ( string_starts_with part name ) { ^ @ ?String { F } } {}
    ^ @ ?String { T ( string_substr part 2 ( string_len part ) ) }
}

@ __sc_rounds String text → i {
    : ( Slice u ) b ( string_bytes text )
    : i n ( slice_len [u] b )
    ? | == n 0 > n 9 { ^ 0 } {}
    : ~ i out 0
    : ~ i k 0
    ~ < k n {
        : i d - ( slice_byte b k ) 48
        ? | < d 0 > d 9 { ^ 0 } {}
        = out + * out 10 d
        = k + k 1
    }
    ^ ? > out PG_SCRAM_ROUNDS 0 out
}

// The answer to the server's `r=<nonce>,s=<salt>,i=<rounds>`. F when it is not
// that, or not an answer to this login: its nonce has to begin with ours.
@ pg_scram_final PgScram x String password s nonce String server → ?PgProof {
    : ( Vec String ) parts ( string_split server `,` )
    ? < ( vec_len [String] parts ) 3 { ^ @ ?PgProof { F } } {}
    : String p0 ?? ( vec_get [String] parts 0 ) { T v → v F _ → ( string_new ) }
    : String p1 ?? ( vec_get [String] parts 1 ) { T v → v F _ → ( string_new ) }
    : String p2 ?? ( vec_get [String] parts 2 ) { T v → v F _ → ( string_new ) }
    : String both ?? ( __sc_value p0 `r=` ) { T v → v F → { ^ @ ?PgProof { F } } }
    : String salt64 ?? ( __sc_value p1 `s=` ) { T v → v F → { ^ @ ?PgProof { F } } }
    : i rounds ?? ( __sc_value p2 `i=` ) { T v → ( __sc_rounds v ) F → 0 }
    : ( Vec u ) salt ?? ( b64_decode_vec ( string_data salt64 ) ) { T v → v F _ → ( vec_new [u] ) }
    ? | | == rounds 0 == ( vec_len [u] salt ) 0 | ! ( string_starts_with both nonce ) == ( string_len both ) ( nurl_str_len nonce ) { ^ @ ?PgProof { F } } {}

    : ( Vec u ) secret ( __sc_bytes password )
    : ( Vec u ) salted ( pbkdf2_hmac_sha256 secret salt rounds 32 )
    : ( Vec u ) client_word ( bytes_from_str `Client Key` )
    : ( Vec u ) server_word ( bytes_from_str `Server Key` )
    : ( Vec u ) client_key ( hmac_sha256_pure salted client_word )
    : ( Vec u ) server_key ( hmac_sha256_pure salted server_word )
    : ( Vec u ) stored_key ( sha256_pure client_key )

    // The header again, now with what it binds to.
    : ( Vec u ) binding ( bytes_from_str . x header )
    ( bytes_extend_bytes binding . x bound )
    : String message ( string_from `c=` )
    ( string_append message ( b64_encode_vec binding ) )
    ( string_push_str message `,r=` )
    ( string_append message both )

    : String said ( __sc_bare nonce )
    ( string_push_char said 44 )
    ( string_append said server )
    ( string_push_char said 44 )
    ( string_append said message )
    : ( Vec u ) all ( __sc_bytes said )
    : ( Vec u ) mine ( hmac_sha256_pure stored_key all )
    : ( Vec u ) theirs ( hmac_sha256_pure server_key all )
    : ( Vec u ) proof ( vec_with_cap [u] 32 )
    : ( Slice u ) a ( slice_from_vec [u] client_key )
    : ( Slice u ) b ( slice_from_vec [u] mine )
    : ~ i k 0
    ~ < k 32 { ( vec_push [u] proof # u ^^ ( slice_byte a k ) ( slice_byte b k ) ) = k + k 1 }
    ( string_push_str message `,p=` )
    ( string_append message ( b64_encode_vec proof ) )
    : String expected ( string_from `v=` )
    ( string_append expected ( b64_encode_vec theirs ) )
    ^ @ ?PgProof { T @ PgProof { message expected } }
}

// stdlib/std/tls_ident.nu — a TLS identity: a certificate chain and its
// private key, prepared for signing, and the CertificateVerify signature
// made with it. A server's (std/tls_server.nu), and a client's that is
// asked for a certificate (std/tls.nu).
//
//   ( tls_ident_ec chain scalar )          → ( Arc TlsIdent )   EC P-256
//   ( tls_ident_rsa chain sink key )       → ( Arc TlsIdent )   RSA (std/rsa.nu)
//   ( tls_ident_mldsa chain level sk )     → ( Arc TlsIdent )   ML-DSA (std/mldsa.nu)
//   ( tls_cert_entry der )                 → ( Vec u )          one certificate of a chain
//   ( tls_ident_matches id )               → b                  the key is the leaf's
//
// From PEM text: tls_ident_pem (std/net.nu).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/ecdsa_p256.nu`
$ `stdlib/std/mldsa.nu`
$ `stdlib/std/rsa.nu`
$ `stdlib/std/tls_verify.nu`
$ `stdlib/std/tls_wire.nu`

// ── the CertificateVerify signature ───────────────────────────────

// DER-encode a 32-byte big-endian magnitude as an ASN.1 INTEGER.
@ __id_der_int ( Vec u ) out ( Vec u ) v → v {
    : i n ( vec_len [u] v )
    : ~ i s 0
    ~ & < s - n 1 == ( _t_bget v s ) 0 { = s + s 1 }
    : i mag - n s
    : b hi != 0 & ( _t_bget v s ) 128
    ( vec_push [u] out # u 2 )
    ( vec_push [u] out # u ? hi + mag 1 mag )
    ? hi { ( vec_push [u] out # u 0 ) } {}
    : ~ i k s
    ~ < k n { ( vec_push [u] out # u ( _t_bget v k ) ) = k + k 1 }
}

// raw r‖s (64 bytes) → DER SEQUENCE { INTEGER r, INTEGER s }.
@ __id_der_ecdsa ( Vec u ) rs → ( Vec u ) {
    : ( Vec u ) r ( bytes_slice rs 0 32 )
    : ( Vec u ) sv ( bytes_slice rs 32 64 )
    : ( Vec u ) inner ( vec_new [u] )
    ( __id_der_int inner r )
    ( __id_der_int inner sv )
    : ( Vec u ) out ( vec_with_cap [u] + ( vec_len [u] inner ) 2 )
    ( vec_push [u] out # u 48 )
    ( vec_push [u] out # u ( vec_len [u] inner ) )
    ( _tls_cat out inner )
    ^ out
}

// CertificateVerify signed content: 64 × 0x20, the context string, a 0x00
// separator, then the transcript hash through Certificate. The string names
// the side that signs, so neither one's signature serves the other.
@ _tls_cv_content b client ( Vec u ) th → ( Vec u ) {
    : ( Vec u ) m ( vec_new [u] )
    : ~ i k 0
    ~ < k 64 { ( vec_push [u] m # u 32 ) = k + k 1 }
    ( bytes_extend_str m ? client `TLS 1.3, client CertificateVerify` `TLS 1.3, server CertificateVerify` )
    ( vec_push [u] m # u 0 )
    ( _tls_cat m th )
    ^ m
}

// ── identities ────────────────────────────────────────────────────

// What a server, or a client that is asked, presents and signs with: the certificate_list
// (tls_cert_entry blobs, leaf first) and the private key, PREPARED — an
// RSA key's Montgomery contexts and limbs (std/rsa.nu RsaKey), an ML-DSA
// key's NTT forms and Â (std/mldsa.nu MldsaKey) — so nothing the key
// alone determines is derived per handshake. `keytype` 0 = EC P-256
// (`ec`, the 32-byte scalar; ECDSA signing has nothing per key to
// precompute: its fixed-base tables are the generator's, shared by every
// key), 1 = RSA (`rsa`), 2 = ML-DSA (`ml`); the other key fields are
// empty. An identity is never written after it is made and travels in an
// Arc: a listener builds its identities at load, and each handshake on
// each worker takes a count.
: TlsIdent { ( Vec u ) chain i keytype ( Vec u ) ec RsaKey rsa MldsaKey ml }

@ _tls_copy ( Vec u ) b → ( Vec u ) { ^ ( bytes_slice b 0 ( vec_len [u] b ) ) }

@ tls_ident_ec ( Vec u ) cert_chain ( Vec u ) priv → ( Arc TlsIdent ) {
    ^ ( arc_new [TlsIdent] @ TlsIdent { ( _tls_copy cert_chain ) 0 ( _tls_copy priv ) # RsaKey 0 # MldsaKey 0 } )
}

@ tls_ident_rsa ( Vec u ) cert_chain sink RsaKey key → ( Arc TlsIdent ) {
    ^ ( arc_new [TlsIdent] @ TlsIdent { ( _tls_copy cert_chain ) 1 ( vec_new [u] ) key # MldsaKey 0 } )
}

// `level` is 44, 65 or 87 and must match the key the certificate carries.
@ tls_ident_mldsa ( Vec u ) cert_chain i level ( Vec u ) sk → ( Arc TlsIdent ) {
    ^ ( arc_new [TlsIdent] @ TlsIdent { ( _tls_copy cert_chain ) 2 ( vec_new [u] ) # RsaKey 0 ( mldsa_sign_key level sk ) } )
}

@ tls_ident_keytype ( Arc TlsIdent ) id → i { ^ . ( arc_get [TlsIdent] id ) keytype }

// The TLS SignatureScheme for an ML-DSA parameter set
// (draft-ietf-tls-mldsa): mldsa44 0x0904, mldsa65 0x0905, mldsa87 0x0906.
@ __id_mldsa_scheme i level → i {
    ^ ? == level 44 2308 ? == level 65 2309 2310
}

// The SignatureScheme an identity signs CertificateVerify with.
@ _tls_ident_scheme TlsIdent id → i {
    ? == . id keytype 2 { ^ ( __id_mldsa_scheme ( mldsa_key_level . id ml ) ) } {}
    ^ ? == . id keytype 1 2052 1027
}

// Build the CertificateVerify body (SignatureScheme + signature) over the
// SHA-256 digest `cvdig` of the signed content, with identity `id`'s key.
// RSA-PSS (rsa_pss_rsae_sha256, 0x0804) hashes with SHA-256 so the message
// digest IS cvdig; so does EC P-256 (ecdsa_secp256r1_sha256, 0x0403).
// ML-DSA takes `cvc` — the signed *content* — not the digest: it hashes
// internally, so handing it a SHA-256 digest would sign the wrong thing
// and still verify against nothing.
@ _tls_cv_body TlsIdent id ( Vec u ) cvdig ( Vec u ) cvc → ( Vec u ) {
    : i kind . id keytype
    : ( Vec u ) sig ? == kind 2 ( __id_sign_mldsa id cvc ) ? == kind 1 ( __id_sign_rsa id cvdig ) ( __id_sign_ec id cvdig )
    : ( Vec u ) cvbody ( vec_with_cap [u] + ( vec_len [u] sig ) 4 )
    ( _tls_u16 cvbody ( _tls_ident_scheme id ) )
    ( _tls_u16 cvbody ( vec_len [u] sig ) )
    ( _tls_cat cvbody sig )
    ^ cvbody
}

@ __id_sign_ec TlsIdent id ( Vec u ) digest → ( Vec u ) { ^ ( __id_der_ecdsa ( ecdsa_p256_sign . id ec digest ) ) }

@ __id_sign_rsa TlsIdent id ( Vec u ) digest → ( Vec u ) { ^ ( rsa_pss_sign_sha256_key . id rsa digest ( _rand_bytes 32 ) ) }

@ __id_sign_mldsa TlsIdent id ( Vec u ) content → ( Vec u ) { ^ ( mldsa_sign_with . id ml content ( vec_new [u] ) ) }

// Is the identity's key its leaf certificate's? Checked once, when an
// identity is loaded, so a mismatched pair is refused there instead of
// failing every handshake. Nothing is signed: the leaf's public key is
// compared with what the private key determines — P-256: the point d·G;
// RSA: the modulus and exponent; ML-DSA: `tr`, which FIPS 204 keeps in the secret key
// as H(pk) (Algorithm 6), against H of the leaf's key. (A signature made
// and verified here held on to the ML-DSA signer's working memory: ~0.4–
// 0.7 MB more resident for the server's whole life.)
@ tls_ident_matches ( Arc TlsIdent ) a → b {
    : TlsIdent id ( arc_get [TlsIdent] a )
    : ( Vec u ) cb ( vec_new [u] )
    ( vec_push [u] cb # u 0 )
    ( _u24 cb ( vec_len [u] . id chain ) )
    ( _tls_cat cb . id chain )
    : X509 leaf ( tls_leaf_cert ( _tls_hs_wrap 11 cb ) 0 )
    ? ! . leaf ok { ^ F } {}
    ? == . id keytype 0 {
        ? | != . leaf key_alg 2 != . leaf ec_curve 256 { ^ F } {}
        ? != ( vec_len [u] . id ec ) 32 { ^ F } {}
        ^ ( bytes_eq ( p256_ecdh_keygen . id ec ) . leaf ec_point )
    } {}
    ? == . id keytype 1 {
        ? != . leaf key_alg 1 { ^ F } {}
        ? ! ( bytes_eq ( __id_unsigned ( rsa_key_n . id rsa ) ) ( __id_unsigned . leaf rsa_n ) ) { ^ F } {}
        ^ ( bytes_eq ( __id_unsigned ( rsa_key_e . id rsa ) ) ( __id_unsigned . leaf rsa_e ) )
    } {}
    ? | != . leaf key_alg 4 != . leaf ec_curve ( mldsa_key_level . id ml ) { ^ F } {}
    ^ ( bytes_eq . . id ml tr ( shake256_pure . leaf ec_point 64 ) )
}

// A big-endian unsigned integer without its leading zero bytes.
@ __id_unsigned ( Vec u ) n → ( Vec u ) {
    : i len ( vec_len [u] n )
    : ~ i k 0
    ~ & < k len == ( vec_at [u] n k ) 0 { = k + k 1 }
    ^ ( bytes_slice n k len )
}

// Frame one DER certificate as a TLS 1.3 CertificateEntry:
// [u24 cert_len][DER][u16 extensions_len = 0]. Concatenate these (leaf
// first, then intermediates) to form the cert_chain argument of
// tls_accept / tls_accept_rsa.
@ tls_cert_entry ( Vec u ) der → ( Vec u ) {
    : ( Vec u ) e ( vec_new [u] )
    ( _u24 e ( vec_len [u] der ) )
    ( _tls_cat e der )
    ( _tls_u16 e 0 )  // per-cert extensions = empty
    ^ e
}

// An identity that a client shows, and its signer: the CertificateVerify body
// for the digest of the signed content and the content. The signer comes along
// as a value, so that only a program that shows a certificate carries the code
// of the three kinds of signature.
: TlsShown {
    ( Arc TlsIdent ) id
    ( @ ( Vec u ) TlsIdent ( Vec u ) ( Vec u ) ) sign
}

@ tls_shown ( Arc TlsIdent ) id → TlsShown {
    ^ @ TlsShown { ( arc_clone [TlsIdent] id ) \ TlsIdent me ( Vec u ) digest ( Vec u ) content → ( Vec u ) { ^ ( _tls_cv_body me digest content ) } }
}

// The body of the client's CertificateVerify over `content`.
@ _tls_shown_sign TlsShown w ( Vec u ) digest ( Vec u ) content → ( Vec u ) {
    : ( @ ( Vec u ) TlsIdent ( Vec u ) ( Vec u ) ) sign . w sign
    ^ ( sign ( arc_get [TlsIdent] . w id ) digest content )
}

// The certificate_list of an identity as TLS 1.2 has it: without the
// extensions 1.3 puts after each certificate.
@ _tls_chain12 ( Vec u ) chain → ( Vec u ) {
    : ( Vec u ) out ( vec_with_cap [u] ( vec_len [u] chain ) )
    : ~ i at 0
    ~ <= + at 5 ( vec_len [u] chain ) {
        : i end + + at 3 ( _rdint chain at 3 )
        ( _tls_cat out ( bytes_slice chain at end ) )
        = at + + end 2 ( _rdint chain end 2 )
    }
    ^ out
}
